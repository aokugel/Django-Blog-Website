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
| `dns.tf` | The site's two A records, pointing at the VM |

Nothing secret belongs here: the repo is public. State lives in S3, and the one access key is created by hand.

## Settings worth knowing

- **Region.** `us-east-2`, set twice in `main.tf`: the backend and the `region` variable.
- **Bundle.** `medium_3_0`, $24/month (`aws lightsail get-bundles`).
- **Buckets.** `overprovisioned-tfstate` holds Terraform state. `overprovisioned-backups` holds the
  database backups; if you rename it, change `destinationPath` in `k8s/blog/database.yaml` too.
- **SSH key.** `~/.ssh/id_ed25519.pub`, or set `ssh_public_key`.
- **AWS profile.** `export AWS_PROFILE=blog` before any `terraform` or `aws` command.

## Reach the cluster

The API port is closed to the internet, so use an SSH tunnel. It drops when the laptop sleeps;
re-run the `ssh` line when `kubectl` stops answering.

```sh
IP=$(terraform output -raw ip)
ssh ubuntu@$IP sudo cat /etc/rancher/k3s/k3s.yaml > ~/.kube/overprovisioned && chmod 600 ~/.kube/overprovisioned
ssh -fNL 6443:127.0.0.1:6443 ubuntu@$IP
export KUBECONFIG=~/.kube/overprovisioned
kubectl get nodes
```

## Secrets

`k8s/blog/secrets.sops.yaml` is encrypted with the age key named in `.sops.yaml`. The private key
lives in a password manager and in the cluster's `sops-age` secret, nowhere else.

- **Change a value:** `sops k8s/blog/secrets.sops.yaml` decrypts into your editor and re-encrypts on
  save. Commit and push; Flux applies it.
- **Rotate the backup access key:** `aws iam create-access-key --user-name overprovisioned-backups`,
  put both halves in the file as above, then delete the old key.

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
3. Open the tunnel as above, then give the new cluster the age key and start Flux.
   `GITHUB_TOKEN` must belong to the repo owner, because bootstrap adds a deploy key.

   ```sh
   kubectl create namespace flux-system
   kubectl create secret generic sops-age -n flux-system --from-file=age.agekey=$HOME/overprovisioned.agekey
   flux bootstrap github --personal --owner=aokugel --repository=Django-Blog-Website \
     --branch=master --path=k8s/flux
   flux get all -A
   ```

Starting somewhere new entirely adds two one-time steps before this: create the state bucket
(`aws s3api create-bucket` with versioning on), and after the first CI build make the
`django-blog-website` package public in GitHub so the cluster can pull the image.

## Routine

- **Weekly, until metrics exist:** `kubectl -n blog get cluster blog-db -o jsonpath='{.status.conditions}'`
  should show `ContinuousArchiving` as `True`. If archiving breaks, WAL fills the disk in about two weeks.
- **Upgrade k3s:** re-run the command in `cloud-init.sh` on the node with the new version, then
  update the file to match. Expect a few minutes of downtime.
- **Upgrade add-ons:** bump the chart `version` in `k8s/infrastructure/`.
