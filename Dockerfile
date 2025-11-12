# Stage 1: Build
FROM golang:1.25-alpine AS builder

RUN apk add --no-cache git make ca-certificates

WORKDIR /build

# Copy go mod files
COPY go.mod go.sum* ./
RUN go mod download

# Copy source code
COPY . .

# Build the binary
RUN CGO_ENABLED=0 GOOS=linux GOARCH=amd64 go build -o external-dns .

# Stage 2: Runtime
FROM alpine:latest

RUN apk add --no-cache ca-certificates

WORKDIR /app

# Copy binary from builder
COPY --from=builder /build/external-dns /app/external-dns

# Create non-root user
RUN addgroup -S external-dns && adduser -S external-dns -G external-dns

USER external-dns

ENTRYPOINT ["/app/external-dns"]
