// sessiond looks after the login session: lock screen, power, accounts.
package main

import (
	"context"
	"log"
	"os"
	"os/signal"
	"syscall"

	"github.com/godbus/dbus/v5"

	"klara/pod/internal/pam"
	"klara/pod/internal/session"
)

func main() {
	log.SetFlags(0)
	log.SetPrefix("sessiond: ")
	// Passwords pass through: no core dumps, no ptrace by other processes.
	hide()
	if err := pam.Ready(); err != nil {
		// A screen that was locked now could not be opened again. Without
		// this service Klara does not lock.
		log.Printf("not started: %v", err)
		return
	}
	s, err := session.New()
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
