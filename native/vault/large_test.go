package vault

import (
	"crypto/sha256"
	"encoding/json"
	"fmt"
	"io"
	"os"
	"path/filepath"
	"testing"
)

// Opt in because this test writes a multi-gigabyte encrypted archive.
func TestLargeArchive(t *testing.T) {
	if os.Getenv("LD_TEST_LARGE") != "1" {
		t.Skip("set LD_TEST_LARGE=1 for the >4 GiB streaming check")
	}
	root := t.TempDir()
	if err := os.Mkdir(filepath.Join(root, "media"), 0700); err != nil {
		t.Fatal(err)
	}
	var files []entry
	for _, item := range []entry{{"life.db", 4096, ""}, {"media/eeacf075-30da-4b1d-84e3-1e6d302af37a.mp4", (4 << 30) + 12345, ""}} {
		name := filepath.Join(root, item.Path)
		f, err := os.Create(name)
		if err != nil {
			t.Fatal(err)
		}
		if err = f.Truncate(item.Size); err != nil {
			t.Fatal(err)
		}
		if _, err = f.WriteAt([]byte{42}, item.Size-1); err != nil {
			t.Fatal(err)
		}
		h := sha256.New()
		if _, err = io.Copy(h, f); err != nil {
			t.Fatal(err)
		}
		if err = f.Close(); err != nil {
			t.Fatal(err)
		}
		item.SHA256 = fmt.Sprintf("%x", h.Sum(nil))
		files = append(files, item)
	}
	raw, err := json.Marshal(map[string]any{"format": 1, "files": files})
	if err != nil {
		t.Fatal(err)
	}
	if err = os.WriteFile(filepath.Join(root, "manifest.json"), raw, 0600); err != nil {
		t.Fatal(err)
	}
	archive, err := os.Create(filepath.Join(root, "test.tar.age"))
	if err != nil {
		t.Fatal(err)
	}
	defer archive.Close()
	const pass = "synthetic large file fixture"
	if err = pack(archive, root, root, pass); err != nil {
		t.Fatal(err)
	}
	if _, err = archive.Seek(0, io.SeekStart); err != nil {
		t.Fatal(err)
	}
	if err = unpack(archive, "", pass, raw, 1<<40); err != nil {
		t.Fatal(err)
	}
	if _, err = archive.Seek(0, io.SeekStart); err != nil {
		t.Fatal(err)
	}
	dest := t.TempDir()
	if err = unpack(archive, dest, pass, nil, 1<<40); err != nil {
		t.Fatal(err)
	}
	file, err := os.Open(filepath.Join(dest, files[1].Path))
	if err != nil {
		t.Fatal(err)
	}
	defer file.Close()
	h := sha256.New()
	n, err := io.Copy(h, file)
	if err != nil || n != files[1].Size || fmt.Sprintf("%x", h.Sum(nil)) != files[1].SHA256 {
		t.Fatalf("large restore mismatch: %d %v", n, err)
	}
}
