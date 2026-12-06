#!/bin/sh
# Runs once, on the node's first boot: installs single-node k3s with its defaults.
curl -sfL https://get.k3s.io | INSTALL_K3S_VERSION=v1.37.3+k3s1 sh -
