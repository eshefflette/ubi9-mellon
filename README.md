# UBI9 Mellon SAML Reverse Proxy

This project packages and deploys an Apache HTTPD reverse proxy with **mod_auth_mellon** for SAML authentication.

The deployment runs two containers in a single Kubernetes Pod:
- **apache-test-app**: backend HTTP app on port 80
- **mellon-proxy**: HTTPS/SAML gateway on port 443

External traffic enters through an Ingress and is forwarded to the Mellon proxy, which authenticates users with SAML and then proxies requests to the backend app service.

## What This Project Provides

* A container image definition for an Apache + Mellon proxy based on Red Hat UBI 9.
* A Kubernetes manifest (`deploy.yml`) that includes:
  - App and proxy workloads
  - Services and Ingress routing
  - ConfigMaps for Apache/SAML/SSL configuration
  - Secret mounts for private keys

## Container Image (Dockerfile)

The image is built from `redhat/ubi9:latest` and installs:
- `httpd`
- `mod_auth_mellon`
- `mod_ssl`
- `mod_proxy`
- `mod_proxy_http`

It also appends the Mellon module load directive to Apache config and exposes port 443.

## Kubernetes Deployment (deploy.yml)

The manifest currently defines:
- A **Deployment** named `apache-test-app` with two containers:
  - `apache-test-app`: container for a simple HTTP backend (image `gitlab.test.com:5050/containers/httpd:latest`).
  - `mellon-proxy`: side‑car proxy that handles HTTPS and SAML.

The side‑car configuration is illustrated below:
```yaml
- name: mellon-proxy
  image: gitlab.test.com:5050/containers/ubi9-mellon:1.4
  ports:
    - containerPort: 443
      name: https
  volumeMounts:
    - name: ssl-config
      mountPath: /etc/httpd/conf.d/ssl.conf
      subPath: ssl.conf
    - name: mellon-metadata
      mountPath: /etc/httpd/saml2/mellon_metadata.xml
      subPath: mellon-metadata.xml
    - name: idp-metadata
      mountPath: /etc/httpd/saml2/idp_metadata.xml
      subPath: idp-metadata.xml
    - name: mellon-cert
      mountPath: /etc/httpd/saml2/mellon.crt
      subPath: mellon.crt
    - name: mellon-key
      mountPath: /etc/httpd/saml2/mellon.key
      subPath: mellon.key
    - name: server-key
      mountPath: /etc/httpd/ssl/server.key
      subPath: server.key
    - name: server-cert
      mountPath: /etc/httpd/ssl/server.crt
      subPath: server.crt
    - name: httpd-mellon-config
      mountPath: /etc/httpd/conf/httpd.conf
      subPath: httpd.conf
```
The `volumeMounts` reference the ConfigMap and Secret resources defined later in the file.
- **Service** resources for backend HTTP traffic (`apache-test-app-service`) and HTTPS proxy traffic (`mellon-proxy-service`).
- An **Ingress** (`mellon-ingress`) routing host `{{HOST}}` to the Mellon proxy.
- Multiple ConfigMaps for:
  - `ssl-config`: virtual‑host / SSL settings
  - `mellon-metadata.xml`, `idp_metadata.xml`
  - Apache base config and Mellon directives (`httpd.conf`)
- Secret references for private keys: `mellon-key` and `server-key`.

The proxy container mounts these volumes at the appropriate paths inside `/etc/httpd`.

## Auth and Routing Flow
1. Client calls `https://{{HOST}}/`
2. Ingress forwards HTTPS to `mellon-proxy-service:443`.
3. Apache and Mellon enforces SAML authentication (`Require valid-user`).
4. Authenticated requests are proxied to `apache-test-app-service` on HTTP.

## Architecture Diagram

```mermaid
flowchart LR
    A[User Browser] --> B[NGINX Ingress]
    B --> C[mellon-proxy-service 443]
    C --> D[Mellon Proxy Apache mod_auth_mellon]
    D --> E[SAML Identity Provider]
    D --> F[apache-test-app-service 80]
    F --> G[apache-test-app Backend HTTP app]
```

## SAML Login Sequence

```mermaid
sequenceDiagram
    autonumber
    participant User as User Browser
    participant Ingress
    participant Proxy as MellonProxy
    participant IdP as IdentityProvider
    participant App as BackendApp

    User->>Ingress: GET https://{{HOST}}/
    Ingress->>Proxy: Forward request HTTPS 443
    Proxy->>Proxy: Check session auth state
    Proxy-->>User: Redirect to IdP login
    User->>IdP: Authenticate
    IdP-->>User: SAML Response POST
    User->>Proxy: POST /mellon/postResponse
    Proxy->>Proxy: Validate assertion and create session
    Proxy->>App: Proxy request over HTTP
    App-->>Proxy: Backend response
    Proxy-->>User: Protected content
```

## How To Use

### Running Locally with Docker

The container exposes **port 443** (HTTPS). Map it to any available host port (e.g., `8443`).

#### Required Volumes

| File | Container Path | Description |
|------|---------------|-------------|
| `mellon_metadata.xml` | `/etc/httpd/saml2/mellon_metadata.xml` | SP metadata for the IdP |
| `idp_metadata.xml` | `/etc/httpd/saml2/idp_metadata.xml` | Identity Provider metadata |
| `mellon.key` | `/etc/httpd/saml2/mellon.key` | Mellon private key |
| `mellon.cert` or `mellon.crt` | `/etc/httpd/saml2/mellon.cert` | Mellon public certificate |
| `mellon.conf` | `/etc/httpd/conf.d/mellon.conf` | Mellon Apache module config |
| `ssl.conf` | `/etc/httpd/conf.d/ssl.conf` | Apache SSL virtual host config |
| `server.key` | `/etc/httpd/ssl/server.key` | TLS server private key |
| `server.crt` | `/etc/httpd/ssl/server.crt` | TLS server certificate |
| `server.key` | `/etc/pki/tls/private/localhost.key` | System SSL key (required by httpd) |
| `server.crt` | `/etc/pki/tls/certs/localhost.crt` | System SSL cert (required by httpd) |

#### Example Command

```bash
docker run -p 8443:443 \
  -v ./mellon_metadata.xml:/etc/httpd/saml2/mellon_metadata.xml \
  -v ./mellon.key:/etc/httpd/saml2/mellon.key \
  -v ./idp_metadata.xml:/etc/httpd/saml2/idp_metadata.xml \
  -v ./mellon.cert:/etc/httpd/saml2/mellon.cert \
  -v ./mellon.conf:/etc/httpd/conf.d/mellon.conf \
  -v ./ssl.conf:/etc/httpd/conf.d/ssl.conf \
  -v ./server.key:/etc/httpd/ssl/server.key \
  -v ./server.crt:/etc/httpd/ssl/server.crt \
  -v ./server.key:/etc/pki/tls/private/localhost.key \
  -v ./server.crt:/etc/pki/tls/certs/localhost.crt \
  ubi9-mellon:latest
```

Access the proxy at `https://localhost:8443/`.

### Prerequisites
- Docker
- Kubernetes cluster with NGINX Ingress controller
- `kubectl` configured for target cluster
- DNS entry pointing `{{HOST}}` to your Ingress endpoint

### 1. Build the Mellon Proxy Image

```bash
docker build -t gitlab.test.com:5050/containers/ubi9-mellon:{{TAG}} .
```

Replace `{{TAG}}` with a version string.

### 2. Push the Image

```bash
docker push gitlab.test.com:5050/containers/ubi9-mellon:{{TAG}}
```

Update `deploy.yml` before deployment if you use another registry/tag.

### 3. Generate SP Metadata and Mellon Key Pair (Per Environment)

Follow the official Mellon guidance for metadata creation: https://jdennis.fedorapeople.org/doc/mellon-user-guide/mellon_user_guide.html#metadata_creation

```bash
mellon_create_metadata.sh https://{{HOST}}/ https://{{HOST}}/
```

The script produces several files in `/tmp` (or current directory) by default:
- `saml2/metadata.xml` - SP metadata used by the IdP.
- `saml2/mellon.key` - private key for signing SAML assertions.
- `saml2/mellon.crt` - public certificate.

Place these artifacts into Kubernetes resources:

```bash
kubectl create configmap mellon-metadata --from-file=mellon-metadata.xml=saml2/metadata.xml \
  --dry-run=client -o yaml | kubectl apply -f -
kubectl create secret generic mellon-key --from-file=mellon.key=saml2/mellon.key \
  --dry-run=client -o yaml | kubectl apply -f -
kubectl create configmap mellon-cert --from-file=mellon.crt=saml2/mellon.crt \
  --dry-run=client -o yaml | kubectl apply -f -
```

Adjust the paths and names to match your ConfigMap/Secret definitions in `deploy.yml`.

### 4. Generate HTTPD TLS Certificate and Key (Per Environment)

```bash
openssl req -x509 -nodes -newkey rsa:2048 \
    -keyout server.key \
    -out server.crt \
    -days 365 \
    -subj "/CN={{HOST}}"
```

Create corresponding Kubernetes resources:

```bash
kubectl create secret generic server-key --from-file=server.key=./server.key \
  --dry-run=client -o yaml | kubectl apply -f -
kubectl create configmap server-cert --from-file=server.crt=./server.crt \
  --dry-run=client -o yaml | kubectl apply -f -
```

### 5. Verify Deployment

```bash
kubectl get pods
kubectl get svc
kubectl get ingress
kubectl describe ingress mellon-ingress
```

### 6. Validate Authentication and Proxying

Open `https://{{HOST}}/` in a browser.
Expect:
- Unauthenticated requests redirected to SAML login.
- After login, content from backend app is displayed via the proxy.

## Operational Notes
- The deployment uses static host (`httpd.test.com`) and metadata values. Update these for each environment.
- Private keys and certificates must be unique per environment.
- Currently, sensitive material lives in ConfigMaps inside `deploy.yml`. For production, move all secrets to Kubernetes Secrets or an external secret manager.
- The manifest filename is **`deploy.yml`** (not *depoly*). Keep that name unless you rename the file.

## Troubleshooting
- Checklist:
  - Verify Ingress host routing and TLS configuration.
  - Check Mellon proxy logs: `kubectl logs deploy/apache-test-app -c mellon-proxy`
  - Check backend app logs: `kubectl logs deploy/apache-test-app -c apache-test-app`
  - Ensure host DNS points to the correct Ingress IP.
