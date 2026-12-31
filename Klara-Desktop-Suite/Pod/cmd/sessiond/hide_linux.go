package main

import "golang.org/x/sys/unix"

// Passwords pass through: no core dumps, no ptrace by other processes.
func hide() { unix.Prctl(unix.PR_SET_DUMPABLE, 0, 0, 0, 0) }
