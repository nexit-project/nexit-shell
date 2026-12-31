// Package pam checks passwords with the system's PAM and hashes new ones.
package pam

import "errors"

var (
	ErrWrongPassword = errors.New("wrong password")
	ErrUnavailable   = errors.New("password checking is not available")
)
