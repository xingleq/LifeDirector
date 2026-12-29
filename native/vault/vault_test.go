package vault

import (
	"bytes"
	"crypto/sha256"
	"encoding/json"
	"fmt"
	"os"
	"path/filepath"
	"testing"
)

// Optional desktop bridge used only by the end-to-end Flutter test.
func TestFlutterBridge(t *testing.T) {
	if os.Getenv("LD_TEST_BRIDGE") != "1" {
		t.Skip()
	}
	archive := os.Getenv("LD_TEST_ARCHIVE")
	dir := os.Getenv("LD_TEST_DIR")
	password := os.Getenv("LD_TEST_PASSWORD")
	op := os.Getenv("LD_TEST_OP")
	if op == "write" {
		f, err := os.Create(archive)
		if err != nil {
			t.Fatal(err)
		}
		defer f.Close()
		if err = pack(f, dir, os.Getenv("LD_TEST_ROOT"), password); err != nil {
			t.Fatal(err)
		}
		return
	}
	f, err := os.Open(archive)
	if err != nil {
		t.Fatal(err)
	}
	defer f.Close()
	var raw []byte
	if op == "verify" {
		raw, err = os.ReadFile(filepath.Join(dir, "manifest.json"))
		if err != nil {
			t.Fatal(err)
		}
		dir = ""
	}
	if err = unpack(f, dir, password, raw, 1<<30); err != nil {
		t.Fatal(err)
	}
}

func TestArchive(t *testing.T) {
	root := t.TempDir()
	media := "media/eeacf075-30da-4b1d-84e3-1e6d302af37a.mp4"
	if err := os.Mkdir(filepath.Join(root, "media"), 0700); err != nil {
		t.Fatal(err)
	}
	data := bytes.Repeat([]byte("私人视频"), 17001)
	write := func(name string, b []byte) {
		if err := os.WriteFile(filepath.Join(root, name), b, 0600); err != nil {
			t.Fatal(err)
		}
	}
	list := []entry{}
	for _, name := range []string{"life.db", media} {
		write(name, data)
		list = append(list, entry{name, int64(len(data)), fmt.Sprintf("%x", sha256.Sum256(data))})
	}
	manifest, _ := json.Marshal(map[string]any{"format": 1, "files": list})
	write("manifest.json", manifest)
	var b bytes.Buffer
	const pass = "密码-hello-world-123"
	if err := pack(&b, root, root, pass); err != nil {
		t.Fatal(err)
	}
	raw := b.Bytes()
	for _, text := range []string{media, "life.db", "私人视频", pass} {
		if bytes.Contains(raw, []byte(text)) {
			t.Fatal("plaintext leaked")
		}
	}
	if err := unpack(bytes.NewReader(raw), "", pass, manifest, 1<<30); err != nil {
		t.Fatal(err)
	}
	dir := t.TempDir()
	if err := unpack(bytes.NewReader(raw), dir, pass, nil, 1<<30); err != nil {
		t.Fatal(err)
	}
	got, err := os.ReadFile(filepath.Join(dir, media))
	if err != nil || !bytes.Equal(got, data) {
		t.Fatal("media mismatch")
	}
	corrupt := bytes.Clone(raw)
	corrupt[len(raw)-1] ^= 1
	for _, x := range []struct {
		input    []byte
		password string
		limit    int64
	}{
		{raw, "wrong", 1 << 30}, {raw[:len(raw)-1], pass, 1 << 30}, {corrupt, pass, 1 << 30}, {raw, pass, 1024},
	} {
		if unpack(bytes.NewReader(x.input), t.TempDir(), x.password, nil, x.limit) == nil {
			t.Fatal("accepted invalid archive")
		}
	}
	write(media, []byte("changed"))
	if pack(&bytes.Buffer{}, root, root, pass) == nil {
		t.Fatal("accepted changed media")
	}
}
func TestPaths(t *testing.T) {
	for _, name := range []string{"../life.db", "/tmp/a", "life.db", "media/../../bad", "media/link", "media/eeacf075-30da-4b1d-84e3-1e6d302af37a.mp4"} {
		e := entry{name, 1, fmt.Sprintf("%x", sha256.Sum256(nil))}
		m, _ := json.Marshal(map[string]any{"format": 1, "files": []entry{{"life.db", 1, e.SHA256}, e, e}})
		if _, err := entries(m, 10); err == nil {
			t.Fatal(name)
		}
	}
}
