# Pin the build image to the current stable toolchain so CI and local
# containers do not silently diverge from the release SDK.
ARG FLUTTER_IMAGE=ghcr.io/cirruslabs/flutter:3.50.0
FROM ${FLUTTER_IMAGE}

WORKDIR /app

COPY pubspec.yaml pubspec.lock ./

RUN flutter pub get

COPY . .

EXPOSE 8080

CMD ["flutter", "run", "-d", "web-server", "--web-port", "8080", "--web-hostname", "0.0.0.0"]
