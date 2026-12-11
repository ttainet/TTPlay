package userdata

import (
	"database/sql"
	"encoding/base64"
	"encoding/hex"
	"errors"
	"fmt"
	"strings"
	"ttplay/media_library/internal/account"
)

// Records are immutable at a revision. Replacing an entity gives it a new
// revision so clients can keyset-page current state even during concurrent writes.
type LibraryRecord struct {
	SourceCount int32  `json:"source_count,omitempty"`
	Kind        string `json:"kind"`
	Key         string `json:"key"`
	Digest      string `json:"digest"`
	Ciphertext  string `json:"ciphertext,omitempty"`
	Deleted     bool   `json:"deleted,omitempty"`
	Revision    int64  `json:"revision"`
}
type LibraryAck struct {
	Revision int64 `json:"revision"`
	Applied  bool  `json:"applied"`
}

func (s *Service) AccountLibraryPage(p *account.Principal, after int64) ([]LibraryRecord, error) {
	page, _, err := s.AccountLibraryPageWithLimit(p, after)
	return page, err
}

func (s *Service) AccountLibraryPageWithLimit(p *account.Principal, after int64) ([]LibraryRecord, bool, error) {
	return s.accountLibraryPage(p, after, false)
}

func (s *Service) AccountLibraryConfigPage(p *account.Principal, after int64) ([]LibraryRecord, bool, error) {
	return s.accountLibraryPage(p, after, true)
}

func (s *Service) accountLibraryPage(p *account.Principal, after int64, configOnly bool) ([]LibraryRecord, bool, error) {
	if p == nil || p.AccountID == "" {
		return nil, false, ErrUnauthorized
	}
	query := "SELECT kind,entity_key,digest,ciphertext,deleted,revision FROM account_library_records WHERE account_id=? AND revision>? ORDER BY revision LIMIT 100"
	if configOnly {
		query = "SELECT kind,entity_key,digest,ciphertext,deleted,revision FROM account_library_records WHERE account_id=? AND kind <> 'media' AND revision>? ORDER BY revision LIMIT 100"
	}
	rows, err := s.store.ReadDB().Query(query, p.AccountID, after)
	if err != nil {
		return nil, false, err
	}
	defer rows.Close()
	out := make([]LibraryRecord, 0)
	size := 0
	for rows.Next() {
		var item LibraryRecord
		if err := rows.Scan(&item.Kind, &item.Key, &item.Digest, &item.Ciphertext, &item.Deleted, &item.Revision); err != nil {
			return nil, false, err
		}
		if len(out) > 0 && size+len(item.Ciphertext) > 2<<20 {
			return out, true, nil
		}
		size += len(item.Ciphertext)
		out = append(out, item)
	}
	if rows.Err() != nil {
		return nil, false, rows.Err()
	}
	more := len(out) == 100
	if devID := strings.TrimSpace(p.DeviceID); devID != "" {
		nowMs := s.nowFn().UnixMilli()
		if configOnly {
			_, _ = s.store.DB().Exec(`
				UPDATE devices
				SET last_sync_at = MAX(COALESCE(last_sync_at, 0), ?),
				    last_library_pull_at = MAX(COALESCE(last_library_pull_at, 0), ?)
				WHERE id = ? AND account_id = ?`,
				nowMs, nowMs, devID, p.AccountID,
			)
		} else {
			syncedRev := int64(0)
			if len(out) > 0 {
				syncedRev = out[len(out)-1].Revision
			} else if after > 0 {
				var headRev int64
				if qErr := s.store.ReadDB().QueryRow(
					`SELECT COALESCE(MAX(revision), 0) FROM account_library_records WHERE account_id = ?`,
					p.AccountID,
				).Scan(&headRev); qErr == nil {
					if after < headRev {
						syncedRev = after
					} else {
						syncedRev = headRev
					}
				}
			}
			_, _ = s.store.DB().Exec(`
				UPDATE devices
				SET last_sync_at = MAX(COALESCE(last_sync_at, 0), ?),
				    last_library_pull_at = MAX(COALESCE(last_library_pull_at, 0), ?),
				    last_library_revision = MAX(last_library_revision, ?)
				WHERE id = ? AND account_id = ?`,
				nowMs, nowMs, syncedRev, devID, p.AccountID,
			)
		}
	}
	return out, more, nil
}

var ErrLibraryAdvanced = errors.New("account library advanced")

func validDigest(value string) bool {
	if len(value) != 64 {
		return false
	}
	_, err := hex.DecodeString(value)
	return err == nil
}
func (s *Service) MergeAccountLibrary(p *account.Principal, items []LibraryRecord, after ...int64) ([]LibraryAck, error) {
	if p == nil || p.AccountID == "" {
		return nil, ErrUnauthorized
	}
	if len(items) == 0 || len(items) > 100 {
		return nil, ErrInvalidInput
	}
	for _, v := range items {
		switch v.Kind {
		case "mount", "range", "folder", "credential", "media", "iptv", "connection", "scan_state":
		default:
			return nil, ErrInvalidInput
		}
		if !validDigest(v.Key) || !validDigest(v.Digest) || v.Revision < 0 || v.SourceCount < 0 || (v.Kind != "media" && v.SourceCount != 0) {
			return nil, ErrInvalidInput
		}
		limit := 32768
		if v.Kind == "media" {
			limit = 6 << 20
		}
		if len(v.Ciphertext) > limit {
			return nil, ErrInvalidInput
		}
		if v.Deleted {
			if v.Kind == "media" || v.Ciphertext != "" {
				return nil, ErrInvalidInput
			}
		} else {
			raw, err := base64.StdEncoding.DecodeString(v.Ciphertext)
			if err != nil || len(raw) < 28 {
				return nil, fmt.Errorf("%w: invalid encrypted record", ErrInvalidInput)
			}
		}
	}
	nowMs := s.nowFn().UnixMilli()
	devID := strings.TrimSpace(p.DeviceID)
	tx, err := s.store.DB().Begin()
	if err != nil {
		return nil, err
	}
	defer tx.Rollback()
	var prevHead int64
	if err := tx.QueryRow("SELECT COALESCE(MAX(revision),0) FROM account_library_records WHERE account_id=?", p.AccountID).Scan(&prevHead); err != nil {
		return nil, err
	}
	hasAfterCursor := 0
	if len(after) > 0 {
		hasAfterCursor = 1
		if prevHead != after[0] {
			return nil, ErrLibraryAdvanced
		}
	}
	changed := false
	anyApplied := false
	var maxAppliedRev int64
	acks := make([]LibraryAck, 0, len(items))
	for _, v := range items {
		var rev int64
		var digest string
		var deleted bool
		err = tx.QueryRow("SELECT revision,digest,deleted FROM account_library_records WHERE account_id=? AND kind=? AND entity_key=?", p.AccountID, v.Kind, v.Key).Scan(&rev, &digest, &deleted)
		if err != nil && !errors.Is(err, sql.ErrNoRows) {
			return nil, err
		}
		if rev > 0 && digest == v.Digest && deleted == v.Deleted {
			acks = append(acks, LibraryAck{rev, true})
			anyApplied = true
			if rev > maxAppliedRev {
				maxAppliedRev = rev
			}
			continue
		}
		if rev != v.Revision {
			if len(after) > 0 {
				return nil, ErrLibraryAdvanced
			}
			acks = append(acks, LibraryAck{rev, false})
			continue
		}
		result, err := tx.Exec("INSERT OR REPLACE INTO account_library_records (account_id,kind,entity_key,digest,ciphertext,deleted,source_count,updated_at,updated_by_device_id) VALUES (?,?,?,?,?,?,?,?,?)", p.AccountID, v.Kind, v.Key, v.Digest, v.Ciphertext, v.Deleted, v.SourceCount, nowMs, devID)
		if err != nil {
			return nil, err
		}
		changed = true
		anyApplied = true
		rev, err = result.LastInsertId()
		if err != nil {
			return nil, err
		}
		if rev > maxAppliedRev {
			maxAppliedRev = rev
		}
		acks = append(acks, LibraryAck{rev, true})
	}
	if devID != "" {
		if changed || anyApplied {
			if _, err := tx.Exec(`
				UPDATE devices
				SET last_sync_at = MAX(COALESCE(last_sync_at, 0), ?),
				    last_library_push_at = MAX(COALESCE(last_library_push_at, 0), ?),
				    last_library_revision = CASE
				        WHEN ? > 0 AND (? = 1 OR last_library_revision >= ?)
				        THEN MAX(last_library_revision, ?)
				        ELSE last_library_revision
				    END
				WHERE id = ? AND account_id = ?`,
				nowMs, nowMs, maxAppliedRev, hasAfterCursor, prevHead, maxAppliedRev, devID, p.AccountID,
			); err != nil {
				return nil, err
			}
		} else {
			if _, err := tx.Exec(`
				UPDATE devices
				SET last_sync_at = MAX(COALESCE(last_sync_at, 0), ?)
				WHERE id = ? AND account_id = ?`,
				nowMs, devID, p.AccountID,
			); err != nil {
				return nil, err
			}
		}
	}
	if err := tx.Commit(); err != nil {
		return nil, err
	}
	if changed && s.hub != nil {
		s.hub.PublishToAccount(p.AccountID, "account-library.changed", map[string]any{})
	}
	return acks, nil
}
