#!/usr/bin/env bash
#
# Prepara la máquina negocio como servidor web (Apache)
#
set -xeu

# Instalar Apache y curl para las pruebas
apt-get update
apt-get install -y apache2 curl

# Dejar Apache arrancado y habilitado
systemctl enable --now apache2