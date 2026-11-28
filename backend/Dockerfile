# Build. Builds for whatever machine runs it (arm64 on the Oracle server).
FROM golang:1.27-alpine AS build
WORKDIR /src
COPY go.mod go.sum ./
RUN go mod download
COPY . .
ARG VERSION=dev
RUN CGO_ENABLED=0 go build -trimpath -ldflags "-s -w -X main.version=${VERSION}" -o /out/api ./cmd/api \
 && CGO_ENABLED=0 go build -trimpath -ldflags "-s -w" -o /out/navid-admin ./cmd/navid-admin \
 && mkdir -p /out/data/files

# Run: no shell, no package manager, non-root (uid 65532).
FROM gcr.io/distroless/static-debian12:nonroot
COPY --from=build /out/api /api
COPY --from=build /out/navid-admin /navid-admin
# Encrypted record copies live here; mount a volume on /data in prod.
COPY --from=build --chown=65532:65532 /out/data /data
ENV NAVID_STORAGE_DIR=/data/files
EXPOSE 8080
USER nonroot:nonroot
ENTRYPOINT ["/api"]
