FROM docker.io/cloudflare/workerd:1.20261217.1

COPY config.capnp worker.js /worker/

ENTRYPOINT ["/usr/local/bin/workerd", "serve", "--experimental", "/worker/config.capnp"]
