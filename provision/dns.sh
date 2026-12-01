#!/usr/bin/env bash
#
# Instala y configura el servidor DNS (BIND9) de borja.test
#
set -xeu

# Instalar BIND y las herramientas dig y nslookup
apt-get update
apt-get install -y bind9 bind9-dnsutils

# Copiar la configuración
cp -vf /vagrant/files/dns/named.conf.options /etc/bind/named.conf.options
cp -vf /vagrant/files/dns/named.conf.local /etc/bind/named.conf.local
chown root:bind /etc/bind/named.conf.options /etc/bind/named.conf.local

# Copiar las zonas: tienen que ser del usuario bind para que BIND las lea
cp -vf /vagrant/files/dns/db.borja.test /var/lib/bind/db.borja.test
cp -vf /vagrant/files/dns/db.192.168.57 /var/lib/bind/db.192.168.57
chown bind:bind /var/lib/bind/db.borja.test /var/lib/bind/db.192.168.57

# Comprobar la configuración y las zonas antes de reiniciar
named-checkconf
named-checkzone borja.test /var/lib/bind/db.borja.test
named-checkzone 57.168.192.in-addr.arpa /var/lib/bind/db.192.168.57

# Reiniciar BIND y dejarlo habilitado
systemctl restart named
systemctl enable named