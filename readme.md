# Traefik Setup with Docker Compose

This is a reusable Traefik configuration for use on a virtual server or for local development with Docker Compose.
It uses:
 - [Traefik 3](https://traefik.io/traefik/)
 - [Docker](https://www.docker.com/)
 - [Let's Encrypt](https://letsencrypt.org/) (optional)

> [!NOTE]
> Check out **solidtime - The modern Open Source Time-Tracker** at [solidtime.io](https://www.solidtime.io)

## Table of contents

 * [Production setup](#production-setup)
    + [Setting up Traefik](#setting-up-traefik)
    + [Traefik dashboard](#traefik-dashboard)
    + [Connect a Docker Compose service to the reverse proxy](#connect-a-docker-compose-service-to-the-reverse-proxy)
    + [SSL configuration](#ssl-configuration)
    + [Global middlewares](#global-middlewares)
    + [Access Logs](#access-logs)
    + [Read-only container](#read-only-container)
    + [IPv6](#ipv6)
 * [Setup for local development](#setup-for-local-development)
    + [Setting up Traefik](#setting-up-traefik-1)
    + [Network exposure](#network-exposure)
    + [Traefik dashboard](#traefik-dashboard-1)
    + [Connect a Docker Compose service to the reverse proxy](#connect-a-docker-compose-service-to-the-reverse-proxy-1)
    + [Enable SSL locally](#enable-ssl-locally)
    + [Enable SSL in the Docker Compose file](#enable-ssl-in-the-docker-compose-file)
 * [FAQ](#faq)
 * [Credits](#credits)
 * [License](#license)

## Production setup

### Setting up Traefik

1. Clone the repository
   ```bash
   git clone https://github.com/korridor/reverse-proxy-docker-traefik.git
   cd reverse-proxy-docker-traefik
   ```
2. Copy the default configuration
   ```bash
   cp docker-compose.prod.yml docker-compose.yml
   cp -r configs-prod configs
   echo "{}" > certificates/acme.json
   chmod 600 certificates/acme.json
   ```
   The `routing` network has IPv6 enabled, which needs Docker 27 or newer and IPv6 enabled on the server (check with `docker version`).
   Otherwise Traefik does not start: remove `enable_ipv6: true` from `docker-compose.yml` (see [IPv6](#ipv6)).
3. Replace the domain of the dashboard (`reverse-proxy.somedomain.com` in `configs/dynamic/dashboard.yml`)
   ```yaml
   http:
     routers:
       traefik:
         rule: Host(`reverse-proxy.somedomain.com`)
         # ...
       traefik-http-redirect:
         rule: Host(`reverse-proxy.somedomain.com`)
         # ...
   ```
4. Set the password for the dashboard (in `configs/dynamic/dashboard.yml`).
   The shipped placeholder rejects every password, so the dashboard stays locked until you replace it.
    ```yaml
   http:
     # ...
     middlewares:
       dashboardauth:
         basicAuth:
           users:
             - "user1:CHANGE_ME_REPLACE_WITH_BCRYPT_HASH"
    ```  
     - Generate the bcrypt hash locally (you will be asked for the password):
       ```bash
       htpasswd -nB user1
       ```
     - If `htpasswd` is not installed, use Docker:
       ```bash
       docker run --rm -it httpd:2.4 htpasswd -nB user1
       ```
     - Do not use online generators: you would type your real password into someone else's website.
     - Keep the default bcrypt cost: Traefik checks the hash on every request, so a higher cost (`-C`) costs CPU on each request and makes the server easier to overload. Use a long random password instead.
5. Replace the email address for Let's Encrypt (`mail@somedomain.com` in `configs/traefik.yml`)
    ```yaml
    certificatesResolvers:
      letsencrypt:
        acme:
          # ...
          email: mail@somedomain.com
    ```
6. Start the container
   ```bash
   docker compose up -d
   ```
7. Check that Traefik is running smoothly
   ```bash
   docker compose logs
   ```

### Traefik dashboard

The Traefik dashboard is now available at:
```
https://reverse-proxy.somedomain.com
```
The dashboard shows you the configured routers, services, middlewares, etc.

### Connect a Docker Compose service to the reverse proxy

```yaml
version: '3.8'
networks:
  frontend:
    external: true
    name: reverse-proxy-docker-traefik_routing
services:
  someservice:
    restart: always
    # ...
    labels:
      - "traefik.enable=true"
      - "traefik.docker.network=reverse-proxy-docker-traefik_routing"
      # https
      - "traefik.http.routers.someservice.rule=Host(`someservice.com`)"
      - "traefik.http.routers.someservice.tls=true"
      - "traefik.http.routers.someservice.tls.certresolver=letsencrypt"
      - "traefik.http.routers.someservice.entrypoints=websecure"
      # http (redirect to https)
      - "traefik.http.routers.someservice-http.rule=Host(`someservice.com`)"
      - "traefik.http.routers.someservice-http.entrypoints=web"
      - "traefik.http.routers.someservice-http.middlewares=redirect-to-https@file"
    networks:
     - frontend
     - ...
```

**Password protection for a service with basic auth**

```yaml
services:
  someservice:
    # ...
    labels:
      # ...
      - "traefik.http.routers.someservice.middlewares=someservice-auth"
      - "traefik.http.middlewares.someservice-auth.basicauth.users=<escaped-bcrypt-hash>"
```

Inside a Docker Compose file every `$` in the hash has to be escaped as `$$`.
You can generate the **escaped** hash locally with the following command (you will be asked for the password):

```bash
htpasswd -nB user1 | sed -e 's/\$/\$\$/g'
```

**Specifying the port if a service exposes multiple ports**

If your service exposes multiple ports, Traefik does not know which one it should use.
With this line you can select one:

```yaml
services:
  someservice:
    # ...
    labels:
      # ...
      - "traefik.http.services.someservice.loadbalancer.server.port=8080"
```

### SSL configuration

By default, the SSL configuration is set so that [SSL Labs](https://www.ssllabs.com/) gives an `A` rating.

If you want an `A+` rating, you need to use HSTS (HTTP Strict Transport Security).
The setup includes a global middleware called `hsts-minimal@file` that can be used to activate HSTS in a simple setting.
See "Global middlewares" for more information.

### Global middlewares

**hsts-minimal@file**

Adds the HSTS header to the HTTP response without `includeSubDomains` and `preload`.
The `max-age` is set to one year / 31536000 seconds.

**hsts-standard@file**

Adds the HSTS header to the HTTP response with `includeSubDomains` and no `preload`.
The `max-age` is set to one year / 31536000 seconds.

**hsts-full@file**

Adds the HSTS header to the HTTP response with `includeSubDomains` and `preload`.
The `max-age` is set to one year / 31536000 seconds.

**redirect-to-https@file**

Adds a permanent redirect to HTTPS.

**redirect-non-www-to-www@file**

Adds a permanent redirect (HTTP 301) from non-www domains to the HTTPS www domain.
Examples:
- `https://example.test` -> `https://www.example.test`
- `http://example.test` -> `https://www.example.test`

**redirect-www-to-non-www@file**

Adds a permanent redirect (HTTP 301) from www domains to the HTTPS non-www domain.
Examples:
- `https://www.example.test` -> `https://example.test`
- `http://www.example.test` -> `https://example.test`

### Access Logs

To enable the Traefik access logs in the production configuration, open the file `traefik.yml` within the config folder and uncomment the `accessLog` section.

```yml
# Access logs
accessLog: {}
```

The access logs are written to stdout and can be viewed with `docker compose logs`.

### Read-only container

The production Traefik container runs with a read-only filesystem (`read_only: true`) and without the ability to gain new privileges (`no-new-privileges:true`).
This limits what an attacker can do if Traefik is ever compromised.

Traefik can only write to mounted volumes and to `/tmp`, which is kept in memory (`tmpfs`) and used by the `buffering` middleware for bodies over 1 MB. If you write logs to files (`filePath` in `log` or `accessLog`) or use plugins, uncomment the matching volume in `docker-compose.yml`:

```yaml
    volumes:
      # ...
      - ./logs:/var/log/traefik
      - ./plugins-storage:/plugins-storage
```

Without these volumes Traefik keeps running, but file logs are lost and plugins are disabled.

### IPv6

The `routing` network has IPv6 enabled (`enable_ipv6: true`), which needs Docker 27 or newer.
Docker picks a private IPv6 subnet for the network automatically and translates it to your server's public address, just like it does for IPv4.

This matters for two reasons:

- **IPv6-only servers**: Traefik needs IPv6 to reach Let's Encrypt. Without it, no certificates are issued or renewed. Services connected to the `routing` network also get outgoing IPv6 this way.
- **Real client IPs**: Without IPv6 on the network, Docker forwards IPv6 visitors to Traefik over IPv4, and Traefik sees Docker's gateway address instead of the visitor's address. This breaks access logs and IP-based middlewares like `ipAllowList` or `rateLimit`.

If your server does not support IPv6 at all (IPv6 disabled in the kernel) or runs an older Docker version, Traefik will not start. Remove `enable_ipv6: true` from your `docker-compose.yml` in that case.

**Existing installations** keep working without IPv6, since `git pull` does not change your `docker-compose.yml`.
To enable IPv6, add `enable_ipv6: true` to the `routing` network in your `docker-compose.yml`.
Docker then has to recreate the network, which only works when no other container is connected to it:

1. Run `docker compose down` in the project of every service that is connected to the `routing` network.
   Do not use `docker compose stop`: stopped containers still refer to the old network and fail to start after it was recreated.
2. Recreate Traefik and the network
   ```bash
   docker compose down
   docker compose up -d
   ```
3. Start your other services again with `docker compose up -d`

> [!WARNING]
> If you run `docker compose up -d` while other services are still connected, Docker stops Traefik and fails to recreate the network, so all your sites are offline. Run the steps above to recover.

The same steps apply if you want to disable IPv6 again.

## Setup for local development

### Setting up Traefik

1. Clone the repository
   ```bash
   git clone https://github.com/korridor/reverse-proxy-docker-traefik.git
   cd reverse-proxy-docker-traefik
   ```
2. Copy the default configuration
   ```bash
   ln -s docker-compose.local.yml docker-compose.yml
   ln -s configs-local configs
   ```
   
   If you want to change the configuration, copy it instead of creating a symlink.
   
   ```bash
   cp docker-compose.local.yml docker-compose.yml
   cp -r configs-local configs
   ```
3. Optionally, change the domain of the Traefik dashboard (`reverse-proxy.test` in `configs/dynamic/dashboard.yml`)
   ```yaml
   http:
     routers:
       traefik:
         rule: Host(`reverse-proxy.test`)
         # ...
   ```
4. Start the container
   ```bash
   docker compose up -d
   ```
5. Check that Traefik is running smoothly
   ```bash
   docker compose logs
   ```

### Network exposure

By default the local setup only listens on `127.0.0.1`, so ports 80 and 443 are not reachable from other devices on your network.
This protects your development sites and the Traefik dashboard (which has no password locally) when you are on public Wi-Fi.
On Linux this needs Docker 28 or newer: with older versions, devices on the same local network can still reach ports published to `127.0.0.1` (see the [Docker docs](https://docs.docker.com/engine/network/port-publishing/)).

If you want to access your local services from other devices (for example to test on a phone), create a `.env` file next to your `docker-compose.yml`:

```bash
TRAEFIK_BIND_IP=0.0.0.0
```

Then restart Traefik with `docker compose up -d`.

> [!WARNING]
> With `TRAEFIK_BIND_IP=0.0.0.0` everyone on your network can reach your local services and the Traefik dashboard.

`127.0.0.1` and `0.0.0.0` are IPv4 addresses, so Traefik does not answer on IPv6 (`::1`).
This is fine as long as your local domains point to `127.0.0.1` in `/etc/hosts`.
If a domain only points to `::1`, use `TRAEFIK_BIND_IP=[::1]` instead (this disables IPv4).

### Traefik dashboard

The Traefik dashboard is now available at:
```
http://reverse-proxy.test
```
The dashboard shows you the configured routers, services, middlewares, etc.

### Connect a Docker Compose service to the reverse proxy

```yaml
version: '3.8'
networks:
  frontend:
    external: true
    name: reverse-proxy-docker-traefik_routing
services:
  someservice:
    restart: always
    # ...
    labels:
      - "traefik.enable=true"
      - "traefik.docker.network=reverse-proxy-docker-traefik_routing"
      # http
      - "traefik.http.routers.someservice.rule=Host(`someservice.test`)"
      - "traefik.http.routers.someservice.entrypoints=web"
    networks:
     - frontend
     - ...
```

**Allowing a service to send requests to itself (via someservice.test)**

```yaml
services:
  someservice:
    # ...
    extra_hosts:
      - "someservice.test:10.100.100.10"
```

**Specifying the port if a service exposes multiple ports**

If your service exposes multiple ports, Traefik does not know which one it should use.
With this line you can select one:

```yaml
services:
  someservice:
    # ...
    labels:
      # ...
      - "traefik.http.services.someservice.loadbalancer.server.port=8080"
```

### Enable SSL locally

1. Install [mkcert](https://github.com/FiloSottile/mkcert)

For example on macOS:

```bash
brew install mkcert
brew install nss # if you use Firefox
```

Now install the local CA:

```bash
mkcert -install
```

2. Generate a certificate

Replace `someservice` with the domains that you are using for local development.

```bash
cd certificates
mkcert -key-file local.key.pem -cert-file local.cert.pem "*.local" "*.test" "*.someservice.test" "*.someservice.local"
```

### Enable SSL in the Docker Compose file

```yaml
version: '3.8'
networks:
  frontend:
    external: true
    name: reverse-proxy-docker-traefik_routing
services:
  someservice:
    restart: always
    # ...
    labels:
      - ...
      # http
      - ...
      # https
      - "traefik.http.routers.someservice-https.rule=Host(`someservice.test`)"
      - "traefik.http.routers.someservice-https.entrypoints=websecure"
      - "traefik.http.routers.someservice-https.tls=true"
    networks:
     - frontend
     - ...
```

## FAQ

**I have an IPv6-only server, what do I need to change?**

GitHub currently does not support cloning a repository over IPv6. You can clone from my Codeberg mirror instead:

```bash
git clone https://codeberg.org/korridor/reverse-proxy-docker-traefik.git
```

The production setup already enables IPv6 on the `routing` network (see [IPv6](#ipv6)), so Traefik can reach Let's Encrypt.
If your services use other Docker networks to reach the internet, enable IPv6 on those as well:

```yaml
networks:
  default:
    enable_ipv6: true
```

## Credits

I used the following resources to create this setup:

 - [Traefik docs](https://doc.traefik.io/traefik/)
 - [Traefik v2 and Mastodon, a wonderful couple! by Nicolas Inden](https://www.innoq.com/en/blog/traefik-v2-and-mastodon/)
 - [GitHub repo traefik-example by jamct](https://github.com/jamct/traefik-example)

## License

This configuration is licensed under the MIT License (MIT). Please see [license file](license.md) for more information.

