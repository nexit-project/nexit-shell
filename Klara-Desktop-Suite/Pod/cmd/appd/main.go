// appd orchestrates the AppImages of a Klara session.
package main

import (
	"context"
	"log"
	"os"
	"os/signal"
	"path/filepath"
	"syscall"

	"github.com/godbus/dbus/v5"

	"klara/pod/internal/orchestrator"
)

func main() {
	log.SetFlags(0)
	log.SetPrefix("appd: ")
	home, err := os.UserHomeDir()
	if err != nil {
		log.Fatal(err)
	}
	rt := os.Getenv("XDG_RUNTIME_DIR")
	if rt == "" {
		log.Fatal("XDG_RUNTIME_DIR is not set")
	}
	cache, err := os.UserCacheDir()
	if err != nil {
		log.Fatal(err)
	}
	s, err := orchestrator.New(orchestrator.Config{
		AppsDir:    filepath.Join(home, "Applications"),
		SystemDirs: []string{"/opt/ShellApps"},
		CacheDir:   filepath.Join(cache, "shell"),
		RuntimeDir: filepath.Join(rt, "shell"),
	})
	if err != nil {
		log.Fatal(err)
	}
	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
	defer stop()
	conn, err := dbus.ConnectSessionBus()
	if err != nil {
		log.Fatal(err)
	}
	defer conn.Close()
	if err := s.Run(ctx, conn); err != nil {
		log.Fatal(err)
	}
}
