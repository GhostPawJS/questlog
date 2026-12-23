# Builds the static Linux executable: docker build -f scripts/release/linux.Dockerfile -o out .
FROM ocaml/opam:alpine-ocaml-5.4 AS build
RUN opam install --yes dune
# libcurl with all it needs, as static libraries. Which ones that are changes with Alpine: a name that
# it lacks is skipped here, and a library that is missing after all stops the link below.
USER root
RUN apk add --no-cache pkgconf curl-dev curl-static && \
  for name in openssl-libs zlib brotli zstd nghttp2 nghttp3 ngtcp2 c-ares libidn2 libpsl libunistring; do \
    if apk search -xq "$name-static" | grep -q .; then apk add --no-cache "$name-static"; fi; \
  done
USER opam
WORKDIR /home/opam/questlog
COPY --chown=opam dune-project dune-workspace dune ./
COPY --chown=opam vendor vendor
COPY --chown=opam core core
COPY --chown=opam native native
COPY --chown=opam bin bin
ARG TARGETARCH
RUN --mount=type=cache,id=questlog-$TARGETARCH,target=/home/opam/questlog/_build,uid=1000,sharing=locked QUESTLOG_STATIC=1 opam exec -- dune build --profile release ./bin/main.exe && strip -o /tmp/ghostpaw-questlog _build/default/bin/main.exe

FROM scratch
COPY --from=build /tmp/ghostpaw-questlog /ghostpaw-questlog
