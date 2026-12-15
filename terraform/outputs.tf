output "app_url" {
  description = "Where the service is reachable on this machine"
  value       = "http://localhost:${var.nginx_port}"
}

output "network" {
  value = docker_network.backend.name
}

output "containers" {
  value = [
    docker_container.db.name,
    docker_container.redis.name,
    docker_container.app.name,
    docker_container.nginx.name,
  ]
}
