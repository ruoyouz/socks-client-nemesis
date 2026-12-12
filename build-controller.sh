#!/bin/sh
set -eu
cd "$(dirname "$0")"
export GOCACHE="$PWD/build/go-cache" GOMODCACHE="$PWD/build/mod"
mkdir -p package/bin
cd native
go test ./...
export GOOS=linux GOARCH=arm GOARM=7 CGO_ENABLED=0
go vet ./...
go build -trimpath -ldflags="-s -w" -o ../package/bin/proxy .
