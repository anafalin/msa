# --- build stage ---
FROM golang:1.22-alpine AS build
WORKDIR /src
COPY go.mod ./
RUN go mod download
COPY . .
RUN CGO_ENABLED=0 GOOS=linux go build -ldflags="-s -w" -o /out/booking-service .

# --- runtime stage ---
FROM alpine:3.20
RUN apk add --no-cache curl
WORKDIR /app
COPY --from=build /out/booking-service /app/booking-service
EXPOSE 8080
USER 1000
CMD ["/app/booking-service"]