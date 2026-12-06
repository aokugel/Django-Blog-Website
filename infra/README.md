# Infrastructure and runbook

Terraform for the blog's Kubernetes cluster: one Lightsail VM running k3s, the S3 bucket its
database backs up to, and the site's DNS records. About $25/month.

What runs inside the cluster is defined in [../k8s](../k8s) and applied by Flux. Run every
`terraform` command below from this directory.

| File | What it creates |
|---|---|
| `lightsail.tf` | The VM, its static IP and firewall (22, 80, 443) |
| `cloud-init.sh` | First-boot script that installs k3s |
| `backups.tf` | Backup bucket and the IAM user allowed to write to it |
| `dns.tf` | The site's two A records, switched by the `live` variable |

Nothing secret belongs here: the repo is public. State lives in S3, the one access key is created by
hand, and `*.tfvars` is gitignored.

## Assumptions

Checked against the account on 2026-12-05; re-check if much time has passed.

- **Region.** `us-east-2`, where the old EC2 box and RDS live. It is set twice in `main.tf`: the
  backend and the `region` variable.
- **Bundle.** `medium_3_0` is $24/month there (`aws lightsail get-bundles`).
- **Bucket names.** `overprovisioned-tfstate` and `overprovisioned-backups` were free. If you
  rename the backup bucket, change `destinationPath` in `k8s/blog/database.yaml` too.
- **DNS records.** The apex and `www` are plain A records, which `dns.tf` requires.
- **SSH key.** `~/.ssh/id_ed25519.pub`, or set `ssh_public_key`.

## First-time setup

Tools: `terraform`, `aws`, `kubectl`, `flux`, `sops`, `age`.

**1. State bucket** (once):

```sh
aws s3api create-bucket --bucket overprovisioned-tfstate --region us-east-2 \
  --create-bucket-configuration LocationConstraint=us-east-2
aws s3api put-bucket-versioning --bucket overprovisioned-tfstate --versioning-configuration Status=Enabled
```

**2. Apply.** Put the old EC2 box's IP in `terraform.tfvars` (gitignored) as `old_ip = "x.x.x.x"`.

```sh
terraform init
terraform apply
```

This does not move the site. The A records keep pointing at `old_ip`; only their TTL drops to 60 seconds.

**3. Reach the cluster.** The API port is closed to the internet, so use an SSH tunnel.

```sh
IP=$(terraform output -raw ip)
ssh ubuntu@$IP sudo cat /etc/rancher/k3s/k3s.yaml > ~/.kube/overprovisioned && chmod 600 ~/.kube/overprovisioned
ssh -fNL 6443:127.0.0.1:6443 ubuntu@$IP
export KUBECONFIG=~/.kube/overprovisioned
kubectl get nodes
```

**4. Secrets.** Generate the age key outside any repo and keep a copy in a password manager.
Without it, the secrets in git can't be read.

```sh
age-keygen -o ~/overprovisioned.agekey          # prints the public key
kubectl create namespace flux-system
kubectl create secret generic sops-age -n flux-system --from-file=age.agekey=$HOME/overprovisioned.agekey
aws iam create-access-key --user-name overprovisioned-backups
```

From the repo root, put the public key in `.sops.yaml`, then create the one encrypted secret file.
Use the `SECRET_KEY` from the old box's `.env` so existing sessions stay valid.

```sh
kubectl create secret generic blog --dry-run=client -o yaml \
  --from-literal=SECRET_KEY=... --from-literal=ACCESS_KEY_ID=... --from-literal=ACCESS_SECRET_KEY=... \
  > k8s/blog/secrets.sops.yaml
sops --encrypt --in-place k8s/blog/secrets.sops.yaml
git add .sops.yaml k8s/blog/secrets.sops.yaml && git commit -m "Add encrypted secrets" && git push
```

**5. Flux.** `GITHUB_TOKEN` needs write access to this repo.

```sh
flux bootstrap github --personal --owner=aokugel --repository=Django-Blog-Website \
  --branch=k8s-migration --path=k8s/flux
flux get all -A
```

**6. Image access.** After the first CI build, make the `django-blog-website` package public in
GitHub (Packages, Package settings). New packages are private, and the cluster's pulls fail with a 401.

The certificate stays "not ready" until cutover, because Let's Encrypt validates over DNS that
still points at the old box.

## Cutover

1. Check the new stack while DNS still points at the old one:
   `curl -k --resolve anthonykugel.com:443:$IP https://anthonykugel.com/`
2. Compare the old box's nginx site config against `k8s/blog/app.yaml` for redirects, headers or
   limits that need carrying over.
3. Freeze writes: `sudo systemctl stop gunicorn` on the old box.
4. Copy the data. The old box's `pg_dump` is too old for Postgres 16, so dump through it from your laptop:

   ```sh
   ssh -fNL 5433:<rds-host>:5432 ubuntu@<old box>
   docker run --rm -e PGPASSWORD=... postgres:16 \
     pg_dump -Fc --no-owner --no-acl -h host.docker.internal -p 5433 -U <user> <db> > blog.dump
   kubectl -n blog exec -i blog-db-1 -c postgres -- \
     pg_restore --clean --if-exists --no-owner --role=app -U postgres -d app < blog.dump
   ```

5. Move DNS: `terraform apply -var live=true`.
6. Issue the certificate now instead of waiting out cert-manager's retry backoff:
   `kubectl -n blog delete certificate blog-tls` (it is recreated at once). Expect 1 to 3 minutes of
   certificate errors.
7. Keep `blog.dump` somewhere safe until the old box and RDS are gone.

**Rollback** in the first week: `terraform apply -var live=false`, then start gunicorn on the old
box. Comments posted on the new site in between are lost unless you dump them back.

Once it has held for a week: set `live`'s default to `true`, delete the `old_ip` variable, merge
`k8s-migration` into `master` and re-run the bootstrap command with `--branch=master`.

## Rebuild the node from nothing

The node holds no state that isn't in git or S3.

1. In `k8s/blog/database.yaml`, make the Cluster recover from the backups instead of
   starting empty, and archive under a new name (the old archive must stay untouched):

   ```yaml
   spec:
     bootstrap:
       recovery:
         source: before-rebuild
     externalClusters:
     - name: before-rebuild
       plugin:
         name: barman-cloud.cloudnative-pg.io
         parameters:
           barmanObjectName: backups
           serverName: blog-db
     plugins:
     - name: barman-cloud.cloudnative-pg.io
       isWALArchiver: true
       parameters:
         barmanObjectName: backups
         serverName: blog-db-2
   ```

   Skip this and the site comes back with an empty database.
2. `terraform apply -replace=aws_lightsail_instance.node`
3. Repeat steps 3 to 5 of the first-time setup, reusing the saved age key.

## Routine

- **Weekly, until metrics exist:** `kubectl -n blog get cluster blog-db -o jsonpath='{.status.conditions}'`
  should show `ContinuousArchiving` as `True`. If archiving breaks, WAL fills the disk in about two weeks.
- **Upgrade k3s:** re-run the command in `cloud-init.sh` on the node with the new version, then
  update the file to match. Expect a few minutes of downtime.
- **Upgrade add-ons:** bump the chart `version` in `k8s/infrastructure/`.
