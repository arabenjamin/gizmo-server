FROM golang:1.27.5-alpine3.24 AS builder

WORKDIR /app
COPY go.mod go.sum ./
RUN go mod download
COPY . .
RUN CGO_ENABLED=0 go build -o gizmo-server .

FROM alpine:3.24
WORKDIR /app
COPY --from=builder /app/gizmo-server .
EXPOSE 9090
ENTRYPOINT ["./gizmo-server"]
