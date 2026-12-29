package backupcheck

import (
	"archive/tar"
	"bytes"
	"io"
	"testing"

	"filippo.io/age"
)

func TestArchive(t *testing.T) {
	const password = "测试口令-OnlyForDemo-8802"
	files := map[string][]byte{
		"manifest.json":   []byte(`{"entries":1,"assets":2}`),
		"media/photo.jpg": bytes.Repeat([]byte("demo image"), 10000),
		"media/audio.m4a": bytes.Repeat([]byte("demo audio"), 30000),
	}
	var b bytes.Buffer
	rec, err := age.NewScryptRecipient(password)
	if err != nil {
		t.Fatal(err)
	}
	enc, err := age.Encrypt(&b, rec)
	if err != nil {
		t.Fatal(err)
	}
	tw := tar.NewWriter(enc)
	for path, data := range files {
		if err := tw.WriteHeader(&tar.Header{Name: path, Size: int64(len(data)), Mode: 0600}); err != nil {
			t.Fatal(err)
		}
		if _, err := tw.Write(data); err != nil {
			t.Fatal(err)
		}
	}
	if err := tw.Close(); err != nil {
		t.Fatal(err)
	}
	if err := enc.Close(); err != nil {
		t.Fatal(err)
	}
	blob := b.Bytes()
	for path, data := range files {
		if bytes.Contains(blob, []byte(path)) || bytes.Contains(blob, data) {
			t.Fatal("plaintext visible")
		}
	}
	decrypt := func(pw string, src []byte) ([]byte, error) {
		id, err := age.NewScryptIdentity(pw)
		if err != nil {
			return nil, err
		}
		r, err := age.Decrypt(bytes.NewReader(src), id)
		if err != nil {
			return nil, err
		}
		return io.ReadAll(r)
	}
	t.Run("restore", func(t *testing.T) {
		plain, err := decrypt(password, blob)
		if err != nil {
			t.Fatal(err)
		}
		tr := tar.NewReader(bytes.NewReader(plain))
		seen := map[string]bool{}
		for {
			h, e := tr.Next()
			if e == io.EOF {
				break
			}
			if e != nil {
				t.Fatal(e)
			}
			data, e := io.ReadAll(tr)
			if e != nil || !bytes.Equal(data, files[h.Name]) || seen[h.Name] {
				t.Fatal("mismatch")
			}
			seen[h.Name] = true
		}
		if len(seen) != len(files) {
			t.Fatal("missing file")
		}
	})
	t.Run("wrong_password", func(t *testing.T) {
		if _, err := decrypt("wrong-demo", blob); err == nil {
			t.Fatal("unexpected success")
		}
	})
	t.Run("incomplete_export", func(t *testing.T) {
		if _, err := decrypt(password, blob[:len(blob)-1]); err == nil {
			t.Fatal("unexpected success")
		}
	})
}
