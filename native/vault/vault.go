// Package vault streams a complete local library through an Android document fd.
package vault

import (
	"archive/tar"
	"bytes"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"errors"
	"io"
	"os"
	"path/filepath"
	"regexp"

	"filippo.io/age"
)

const maxManifest = 16 << 20

var invalid = errors.New("invalid snapshot")
var mediaName = regexp.MustCompile(`^media/[0-9a-f-]{36}\.[a-z0-9]{1,8}$`)

type entry struct {
	Path   string
	Size   int64
	SHA256 string
}

func entries(raw []byte, limit int64) ([]entry, error) {
	var m struct {
		Format int
		Files  []entry
	}
	if len(raw) > maxManifest || json.Unmarshal(raw, &m) != nil || m.Format != 1 || len(m.Files) == 0 {
		return nil, invalid
	}
	seen := map[string]bool{}
	for i, e := range m.Files {
		if (i == 0 && e.Path != "life.db") || (i > 0 && !mediaName.MatchString(e.Path)) || seen[e.Path] || e.Size <= 0 || e.Size > limit || len(e.SHA256) != 64 {
			return nil, invalid
		}
		seen[e.Path] = true
		limit -= e.Size
	}
	return m.Files, nil
}
func copyChecked(dst io.Writer, src io.Reader, e entry) error {
	h := sha256.New()
	n, err := io.Copy(io.MultiWriter(dst, h), src)
	if err != nil {
		return err
	}
	if n != e.Size || hex.EncodeToString(h.Sum(nil)) != e.SHA256 {
		return invalid
	}
	return nil
}
func pack(out io.Writer, snapshot, root, password string) error {
	raw, err := os.ReadFile(filepath.Join(snapshot, "manifest.json"))
	if err != nil {
		return err
	}
	list, err := entries(raw, 1<<40)
	if err != nil {
		return err
	}
	r, err := age.NewScryptRecipient(password)
	if err != nil {
		return err
	}
	r.SetWorkFactor(16)
	encrypted, err := age.Encrypt(out, r)
	if err != nil {
		return err
	}
	tw := tar.NewWriter(encrypted)
	header := func(name string, size int64) error {
		return tw.WriteHeader(&tar.Header{Name: name, Size: size, Mode: 0600, Typeflag: tar.TypeReg})
	}
	if err = header("manifest.json", int64(len(raw))); err != nil {
		return err
	}
	if _, err = tw.Write(raw); err != nil {
		return err
	}
	for i, e := range list {
		if err = header(e.Path, e.Size); err != nil {
			return err
		}
		dir := root
		if i == 0 {
			dir = snapshot
		}
		f, err := os.Open(filepath.Join(dir, e.Path))
		if err != nil {
			return err
		}
		err = copyChecked(tw, f, e)
		f.Close()
		if err != nil {
			return err
		}
	}
	if err = tw.Close(); err != nil {
		return err
	}
	return encrypted.Close()
}

// Empty destination performs a full read-back against the original manifest.
func unpack(in io.Reader, dest, password string, expected []byte, limit int64) error {
	identity, err := age.NewScryptIdentity(password)
	if err != nil {
		return err
	}
	identity.SetMaxWorkFactor(16)
	stream, err := age.Decrypt(in, identity)
	if err != nil {
		return err
	}
	tr := tar.NewReader(stream)
	h, err := tr.Next()
	if err != nil || h.Typeflag != tar.TypeReg || h.Name != "manifest.json" || h.Size <= 0 || h.Size > maxManifest {
		return invalid
	}
	raw, err := io.ReadAll(tr)
	if err != nil || (dest == "" && !bytes.Equal(raw, expected)) {
		return invalid
	}
	list, err := entries(raw, limit)
	if err != nil {
		return err
	}
	if dest != "" {
		if err = os.Mkdir(filepath.Join(dest, "media"), 0700); err != nil {
			return err
		}
	}
	for _, e := range list {
		h, err = tr.Next()
		if err != nil || h.Typeflag != tar.TypeReg || h.Name != e.Path || h.Size != e.Size {
			return invalid
		}
		if dest == "" {
			if err = copyChecked(io.Discard, tr, e); err != nil {
				return err
			}
		} else {
			f, err := os.OpenFile(filepath.Join(dest, e.Path), os.O_CREATE|os.O_EXCL|os.O_WRONLY, 0600)
			if err != nil {
				return err
			}
			err = copyChecked(f, tr, e)
			if err == nil {
				err = f.Sync()
			}
			closeErr := f.Close()
			if err != nil {
				return err
			}
			if closeErr != nil {
				return closeErr
			}
		}
	}
	if _, err = tr.Next(); err != io.EOF {
		return invalid
	}
	// Authenticate the final age chunk even when tar reached its end marker.
	if n, err := io.Copy(io.Discard, stream); err != nil || n != 0 {
		return invalid
	}
	if dest != "" {
		return os.WriteFile(filepath.Join(dest, "manifest.json"), raw, 0600)
	}
	return nil
}

// Write owns and closes the detached descriptor.
func Write(fd int64, snapshot, root, password string) error {
	f := os.NewFile(uintptr(fd), "backup")
	if f == nil {
		return invalid
	}
	err := pack(f, snapshot, root, password)
	closeErr := f.Close()
	if err != nil {
		return err
	}
	return closeErr
}

// Read verifies the document or extracts it into a new private directory.
func Read(fd int64, folder, password string, verify bool, limit int64) error {
	f := os.NewFile(uintptr(fd), "backup")
	if f == nil {
		return invalid
	}
	defer f.Close()
	if verify {
		raw, err := os.ReadFile(filepath.Join(folder, "manifest.json"))
		if err != nil {
			return err
		}
		return unpack(f, "", password, raw, 1<<40)
	}
	return unpack(f, folder, password, nil, min(limit, 1<<40))
}
