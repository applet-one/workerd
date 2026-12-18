using Workerd = import "/workerd/workerd.capnp";

const config :Workerd.Config = (
  services = [(
    name = "hello",
    worker = (
      modules = [(name = "worker.js", esModule = embed "worker.js")],
      compatibilityDate = "2026-12-17",
    ),
  )],
  sockets = [(name = "http", address = "*:8080", http = (), service = "hello")],
);
