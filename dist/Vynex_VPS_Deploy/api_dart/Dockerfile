FROM dart:stable AS build
WORKDIR /src
COPY pubspec.* ./
RUN dart pub get
COPY . .
RUN dart compile exe bin/server.dart -o /src/vynex_api_bin

FROM debian:bookworm-slim
WORKDIR /app
RUN apt-get update && \
    DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
      wireguard-tools iproute2 ca-certificates && \
    rm -rf /var/lib/apt/lists/*
COPY --from=build /src/vynex_api_bin /app/vynex_api_bin
COPY web /app/web
EXPOSE 8000 8080
CMD ["/app/vynex_api_bin"]
