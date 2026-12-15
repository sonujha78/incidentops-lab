# ---------- network and volumes ----------
resource "docker_network" "backend" {
  name = "${var.project}-backend"
}

resource "docker_volume" "pgdata" {
  name = "${var.project}-pgdata"
}

resource "docker_volume" "redisdata" {
  name = "${var.project}-redisdata"
}

# ---------- images ----------
resource "docker_image" "postgres" {
  name         = "postgres:16-alpine"
  keep_locally = true
}

resource "docker_image" "redis" {
  name         = "redis:7-alpine"
  keep_locally = true
}

resource "docker_image" "nginx" {
  name         = "nginxinc/nginx-unprivileged:1.27-alpine"
  keep_locally = true
}

resource "docker_image" "app" {
  name         = "incidentops-app:tf-${var.app_version}"
  keep_locally = true

  build {
    context = abspath("${path.module}/../app")
    tag     = ["incidentops-app:tf-${var.app_version}"]
    build_args = {
      APP_VERSION = var.app_version
    }
  }
}

# ---------- data layer ----------
resource "docker_container" "db" {
  name         = "${var.project}-db"
  image        = docker_image.postgres.image_id
  restart      = "unless-stopped"
  memory       = 512
  wait         = true
  wait_timeout = 90

  env = [
    "POSTGRES_USER=${var.postgres_user}",
    "POSTGRES_PASSWORD=${var.postgres_password}",
    "POSTGRES_DB=${var.postgres_db}",
  ]

  volumes {
    volume_name    = docker_volume.pgdata.name
    container_path = "/var/lib/postgresql/data"
  }

  healthcheck {
    test     = ["CMD-SHELL", "pg_isready -U ${var.postgres_user} -d ${var.postgres_db}"]
    interval = "10s"
    timeout  = "3s"
    retries  = 5
  }

  networks_advanced {
    name    = docker_network.backend.name
    aliases = ["db"]
  }
}

resource "docker_container" "redis" {
  name         = "${var.project}-redis"
  image        = docker_image.redis.image_id
  restart      = "unless-stopped"
  memory       = 192
  wait         = true
  wait_timeout = 60

  command = ["redis-server", "--appendonly", "yes", "--maxmemory", "128mb", "--maxmemory-policy", "allkeys-lru"]

  volumes {
    volume_name    = docker_volume.redisdata.name
    container_path = "/data"
  }

  healthcheck {
    test     = ["CMD", "redis-cli", "ping"]
    interval = "10s"
    timeout  = "3s"
    retries  = 5
  }

  networks_advanced {
    name    = docker_network.backend.name
    aliases = ["redis"]
  }
}

# ---------- application ----------
resource "docker_container" "app" {
  name          = "${var.project}-app"
  image         = docker_image.app.image_id
  restart       = "unless-stopped"
  memory        = 256
  read_only     = true
  security_opts = ["no-new-privileges:true"]
  wait          = true
  wait_timeout  = 90

  tmpfs = {
    "/tmp" = ""
  }

  capabilities {
    drop = ["ALL"]
  }

  env = [
    "DATABASE_URL=postgresql://${var.postgres_user}:${var.postgres_password}@db:5432/${var.postgres_db}",
    "REDIS_URL=redis://redis:6379/0",
    "CHAOS_ENABLED=${var.chaos_enabled}",
    "APP_VERSION=${var.app_version}",
  ]

  networks_advanced {
    name    = docker_network.backend.name
    aliases = ["app-blue"] # lets the existing nginx upstream config work unchanged
  }

  depends_on = [docker_container.db, docker_container.redis]
}

# ---------- reverse proxy ----------
resource "docker_container" "nginx" {
  name          = "${var.project}-nginx"
  image         = docker_image.nginx.image_id
  restart       = "unless-stopped"
  memory        = 128
  read_only     = true
  security_opts = ["no-new-privileges:true"]
  wait          = true
  wait_timeout  = 60

  tmpfs = {
    "/tmp" = ""
  }

  capabilities {
    drop = ["ALL"]
  }

  ports {
    internal = 8080
    external = var.nginx_port
  }

  volumes {
    host_path      = abspath("${path.module}/../deploy/nginx/nginx.conf")
    container_path = "/etc/nginx/nginx.conf"
    read_only      = true
  }

  volumes {
    host_path      = abspath("${path.module}/../deploy/nginx/active")
    container_path = "/etc/nginx/active"
    read_only      = true
  }

  healthcheck {
    test     = ["CMD", "wget", "-qO-", "http://127.0.0.1:8080/nginx-health"]
    interval = "10s"
    timeout  = "3s"
    retries  = 5
  }

  networks_advanced {
    name = docker_network.backend.name
  }

  depends_on = [docker_container.app]
}
