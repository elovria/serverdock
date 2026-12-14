package core

import (
	"context"
	"crypto/rand"
	"errors"
	"fmt"
	"io"
	"os"
	"path"
	"path/filepath"
	"sort"
	"strings"
	"time"
	"unicode/utf8"

	"github.com/pkg/sftp"
)

type Entry struct {
	Name       string    `json:"name"`
	Path       string    `json:"path"`
	Kind       string    `json:"kind"`
	Size       int64     `json:"size"`
	ModifiedAt time.Time `json:"modifiedAt"`
}
type Listing struct {
	Path    string  `json:"path"`
	Entries []Entry `json:"entries"`
}

var ErrExists = errors.New("Destination already exists. Choose a different name.")
var ErrRegular = errors.New("Select a regular file, not a directory or symbolic link")

func absolute(remote string) bool {
	return strings.HasPrefix(remote, "/") && !strings.ContainsRune(remote, 0) && utf8.ValidString(remote)
}
func withFiles(ctx context.Context, p Profile, fn func(*sftp.Client) error) error {
	return fileSession(ctx, p, 0, fn)
}

type uploadReader struct {
	ctx  context.Context
	file *os.File
}

func (r uploadReader) Read(dest []byte) (int, error) {
	if err := r.ctx.Err(); err != nil {
		return 0, err
	}
	return r.file.Read(dest)
}

// An in-flight exclusive open may create the remote file before its handle
// reaches us. Allow a short window to receive and close it, then tear down
// an unresponsive transport. Reads from the local source stop immediately.
func fileSession(ctx context.Context, p Profile, grace time.Duration, fn func(*sftp.Client) error) error {
	c, err := Dial(ctx, p)
	if err != nil {
		return err
	}
	defer c.Close()
	done := make(chan struct{})
	defer close(done)
	stop := context.AfterFunc(ctx, func() {
		if grace > 0 {
			select {
			case <-done:
				return
			case <-time.After(grace):
			}
		}
		c.Close()
	})
	defer stop()
	fs, err := sftp.NewClient(c)
	if err != nil {
		return err
	}
	defer fs.Close()
	err = fn(fs)
	if ctx.Err() != nil {
		return ctx.Err()
	}
	return err
}

func ListFiles(ctx context.Context, p Profile, remote string) (Listing, error) {
	if remote != "" && remote != "." && !absolute(remote) {
		return Listing{}, errors.New("Use an absolute remote directory or . for home")
	}
	if remote == "" {
		remote = "."
	}
	var out Listing
	err := withFiles(ctx, p, func(fs *sftp.Client) error {
		dir, err := fs.RealPath(remote)
		if err != nil {
			return err
		}
		if !absolute(dir) {
			return errors.New("The SFTP server returned an invalid path")
		}
		infos, err := fs.ReadDir(dir)
		if err != nil {
			return err
		}
		out.Path = dir
		out.Entries = make([]Entry, 0, len(infos))
		for _, info := range infos {
			name := info.Name()
			if name == "" || name == "." || name == ".." || strings.ContainsAny(name, "/\x00") || !utf8.ValidString(name) {
				continue
			}
			kind := "other"
			switch {
			case info.Mode()&os.ModeSymlink != 0:
				kind = "symbolicLink"
			case info.IsDir():
				kind = "directory"
			case info.Mode().IsRegular():
				kind = "file"
			}
			out.Entries = append(out.Entries, Entry{Name: name, Path: path.Join(dir, name), Kind: kind, Size: info.Size(), ModifiedAt: info.ModTime().UTC()})
		}
		sort.Slice(out.Entries, func(i, j int) bool {
			a, b := out.Entries[i], out.Entries[j]
			if (a.Kind == "directory") != (b.Kind == "directory") {
				return a.Kind == "directory"
			}
			return strings.ToLower(a.Name) < strings.ToLower(b.Name)
		})
		return nil
	})
	return out, err
}

// Stage uploads in the destination directory. The hard-link operation publishes
// the complete file atomically and refuses to replace any existing name.
func Upload(ctx context.Context, p Profile, local, dir string) (string, error) {
	if !absolute(dir) {
		return "", errors.New("Use an absolute remote directory")
	}
	st, err := os.Lstat(local)
	if err != nil {
		return "", err
	}
	if !st.Mode().IsRegular() {
		return "", ErrRegular
	}
	src, err := os.Open(local)
	if err != nil {
		return "", err
	}
	defer src.Close()
	opened, err := src.Stat()
	if err != nil || !os.SameFile(st, opened) {
		return "", ErrRegular
	}
	name := filepath.Base(local)
	if !utf8.ValidString(name) {
		return "", errors.New("Use a UTF-8 filename")
	}
	target := path.Join(dir, name)
	var pending string
	err = fileSession(ctx, p, 750*time.Millisecond, func(fs *sftp.Client) error {
		if _, e := fs.Lstat(target); e == nil {
			return ErrExists
		} else if !os.IsNotExist(e) {
			return e
		}
		if _, ok := fs.HasExtension("hardlink@openssh.com"); !ok {
			return errors.New("This SFTP server does not support safe no-overwrite uploads (hardlink@openssh.com)")
		}
		if err := ctx.Err(); err != nil {
			return err
		}
		tmp := path.Join(dir, ".serverdock-"+rand.Text()+".part")
		f, e := fs.OpenFile(tmp, os.O_CREATE|os.O_WRONLY|os.O_EXCL)
		if e != nil {
			// No reply after an exclusive create leaves the result unknown. Try
			// only our random staging path, never a rejected open or final target.
			if errors.Is(e, sftp.ErrSSHFxConnectionLost) {
				pending = tmp
			}
			return e
		}
		pending = tmp
		defer func() {
			if e := fs.Remove(tmp); e == nil || os.IsNotExist(e) {
				pending = ""
			}
		}()
		if err := ctx.Err(); err != nil {
			_ = f.Close()
			return err
		}
		if e = f.Chmod(0600); e != nil {
			f.Close()
			return e
		}
		n, copyErr := io.Copy(f, uploadReader{ctx, src})
		closeErr := f.Close()
		if copyErr != nil {
			return copyErr
		}
		if closeErr != nil {
			return closeErr
		}
		if n != st.Size() {
			return errors.New("The local file changed during upload")
		}
		if err := ctx.Err(); err != nil {
			return err
		}
		if e = fs.Link(tmp, target); e != nil {
			if _, t := fs.Lstat(target); t == nil {
				return ErrExists
			}
			return fmt.Errorf("Cannot publish without overwriting: %w", e)
		}
		return nil
	})
	// Cancellation can close the first SFTP channel before its deferred
	// removal. Retry only the random staging name for this upload, with a new
	// bounded connection that still checks the same host fingerprint.
	if pending != "" {
		cleanup, cancel := context.WithTimeout(context.WithoutCancel(ctx), 5*time.Second)
		defer cancel()
		if cleanupErr := withFiles(cleanup, p, func(fs *sftp.Client) error { return fs.Remove(pending) }); cleanupErr != nil && !os.IsNotExist(cleanupErr) {
			err = errors.Join(err, fmt.Errorf("Could not clean up temporary upload %q", pending))
		}
	}
	return target, err
}

func Download(ctx context.Context, p Profile, remote, local string) error {
	if !absolute(remote) || remote == "/" || strings.HasSuffix(remote, "/") {
		return ErrRegular
	}
	if _, err := os.Lstat(local); err == nil {
		return ErrExists
	} else if !os.IsNotExist(err) {
		return err
	}
	return withFiles(ctx, p, func(fs *sftp.Client) error {
		info, err := fs.Lstat(remote)
		if err != nil {
			return err
		}
		if !info.Mode().IsRegular() {
			return ErrRegular
		}
		src, err := fs.Open(remote)
		if err != nil {
			return err
		}
		defer src.Close()
		f, err := os.CreateTemp(filepath.Dir(local), ".serverdock-*.part")
		if err != nil {
			return err
		}
		defer os.Remove(f.Name())
		n, copyErr := io.Copy(f, src)
		closeErr := f.Close()
		if copyErr != nil {
			return copyErr
		}
		if closeErr != nil {
			return closeErr
		}
		if n != info.Size() {
			return errors.New("Remote file size changed during download")
		}
		if err := ctx.Err(); err != nil {
			return err
		}
		if err = os.Link(f.Name(), local); os.IsExist(err) {
			return ErrExists
		}
		return err
	})
}
