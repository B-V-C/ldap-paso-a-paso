#!/usr/bin/env bash
#
# Prepara la máquina ldap. OpenLDAP se instala y se configura a mano,
# siguiendo los pasos del apartado 4.2 del enunciado.
#
set -xeu

# Actualizar la lista de paquetes
apt-get update