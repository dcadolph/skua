package main

import "errors"

var (
	// ErrUsage is returned for a bad command, flag, or argument.
	ErrUsage = errors.New("usage")
	// ErrFeed is returned when a weather feed fails or returns bad JSON.
	ErrFeed = errors.New("feed")
)
