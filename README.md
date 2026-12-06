# Overprovisioned

The code behind [anthonykugel.com](https://anthonykugel.com): a Django blog, and everything needed to run it on one small Kubernetes cluster for about $25 a month.

Posts are written in Markdown in the Django admin. Readers can comment and reply; comments are moderated and spam-filtered. There is a small read-only REST API under `/api/`.

## Architecture

```mermaid
%%{init: {"theme": "base", "themeVariables": {"lineColor": "#a1a1aa", "edgeLabelBackground": "#16161a", "primaryColor": "#18181c", "primaryTextColor": "#f4f4f5", "primaryBorderColor": "#2a2a30", "clusterBkg": "#0e0e11", "clusterBorder": "#2a2a30", "titleColor": "#a1a1aa"}}}%%
flowchart TB
    push(["git push"]):::person
    visitor(["Visitor"]):::person

    subgraph github["GitHub"]
        repo[("This repo")]:::store
        ci["Actions<br/>test and build"]
    end

    subgraph node["Lightsail VM running k3s"]
        flux["Flux"]
        traefik["Traefik<br/>+ cert-manager"]
        blog["Blog<br/>Django"]:::accent
        db[("Postgres")]:::store
    end

    s3[("S3 backups")]:::store

    push --> repo
    repo --> ci
    ci -- "new image tag" --> repo
    repo -- manifests --> flux
    ci -- image --> blog
    flux -- applies --> blog
    visitor -- HTTPS --> traefik
    traefik --> blog
    blog --> db
    db -- backups --> s3

    classDef person fill:#0e0e11,stroke:#a5b4fc,color:#f4f4f5
    classDef store fill:#16161a,stroke:#a5b4fc,color:#f4f4f5
    classDef accent fill:#a5b4fc,stroke:#a5b4fc,color:#0e0e11
```

**Serving a page.** Traefik terminates TLS with a Let's Encrypt certificate that cert-manager renews. The blog pod runs gunicorn and serves its own static files with WhiteNoise. Postgres runs in the cluster under the CloudNativePG operator and backs up to S3.

**Shipping a change.** A push runs the tests, builds the image and commits the new image tag back to this repo. Flux, running in the cluster, sees the commit and rolls it out. Nothing deploys from a laptop.

## What's where

| Path | What it is |
|---|---|
| `blog/`, `mysite/`, `templates/`, `static/` | The Django app |
| `Dockerfile` | The production image |
| `k8s/blog/` | The site: app, database, TLS, encrypted secrets |
| `k8s/infrastructure/` | Cluster add-ons: cert-manager, CloudNativePG and its backup plugin |
| `k8s/flux/` | Tells Flux which folders to keep in sync |
| `infra/` | Terraform for the VM, DNS and backup bucket, plus the [runbook](infra/README.md) |
| `.github/workflows/` | Tests, image build, and a check that the built CSS is current |

## Run it locally

Dependencies are managed with [uv](https://docs.astral.sh/uv/), which also installs the pinned Python version.

```sh
export DEBUG=1                          # local only; also supplies a dev SECRET_KEY
docker-compose up -d db                 # Postgres on localhost:5432
uv sync
uv run python manage.py migrate
uv run python manage.py loaddata sample # sample posts and comments
uv run python manage.py runserver
uv run python manage.py test
```

Or run everything in Docker with `docker-compose up --build`. Add a dependency with `uv add <package>` and commit `uv.lock`.

### CSS

Styles are [Tailwind CSS](https://tailwindcss.com/), built with its standalone CLI (no Node). The source is [assets/input.css](assets/input.css). The built `static/css/site.css` is committed, and CI fails if it is stale.

```sh
curl -sSfL -o tailwindcss https://github.com/tailwindlabs/tailwindcss/releases/download/v4.3.3/tailwindcss-macos-arm64 && chmod +x tailwindcss
./tailwindcss -i assets/input.css -o static/css/site.css --minify --watch
```

Always build with `--minify` so the output matches CI. When upgrading Tailwind, change the version here and in [.github/workflows/css.yml](.github/workflows/css.yml), including its checksum.

## Deploy

Push to the branch Flux tracks. The rollout takes a few minutes: migrations run first, and the old version keeps serving until the new one is ready.

- **Deploy now, without waiting for Flux's next check:** `flux reconcile kustomization blog --with-source`
- **Roll back:** `git revert` the "Deploy …" commit and push.
- **Set up, cut over or rebuild the cluster:** follow the [runbook](infra/README.md).

## Configuration

All settings come from environment variables. Locally, copy [.env.example](.env.example) to `.env`. In the cluster they are set in [k8s/blog/app.yaml](k8s/blog/app.yaml), with secrets in `k8s/blog/secrets.sops.yaml`, encrypted with the age key named in [.sops.yaml](.sops.yaml).

| Variable | In production | Default |
|---|---|---|
| `SECRET_KEY` | required | none (a dev key only when `DEBUG=1`) |
| `ALLOWED_HOSTS` | required | `localhost,127.0.0.1` |
| `DB_NAME`, `DB_USERNAME`, `DB_PASSWORD`, `DB_HOST`, `DB_PORT` | supplied by CloudNativePG | the local docker-compose Postgres |
| `HTTPS` | `1`: secure cookies, HSTS, hashed static files, console logging | off |
| `DEBUG` | leave unset | off |

## Roadmap

I might eventually add a dashboard using Plotly, as a way to use Python's data visualization tools.

## Credits

I would not have been able to make this website without the help of djangocentral.com. Styling uses [Tailwind CSS](https://tailwindcss.com/) and its typography plugin. The heading typeface is [Outfit](https://github.com/Outfitio/Outfit-Fonts), self-hosted under the SIL Open Font License ([static/fonts/OFL.txt](static/fonts/OFL.txt)).
