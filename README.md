# Configuración de un servidor LDAP paso a paso

Autor: Borja Valdearenas Cano

Repositorio: <https://github.com/B-V-C/ldap-paso-a-paso>

## 1. Introducción

En esta práctica monto un servidor de directorio con OpenLDAP y hago que Apache valide el acceso a una zona privada de la web contra ese directorio.

Las máquinas están en la red privada `192.168.57.0/24`:

- `dns.borja.test` (`192.168.57.5`): servidor DNS con BIND9 para el dominio `borja.test`.
- `negocio.borja.test` (`192.168.57.7`): servidor web con Apache. La carpeta `/privado` solo la pueden ver los usuarios del grupo `webusers`.
- `ldap.borja.test` (`192.168.57.8`): servidor OpenLDAP con el árbol `dc=borja,dc=test`.

En el directorio hay dos unidades organizativas (`Usuarios` y `Grupos`), el usuario `jdoe`, el grupo `webusers` y una cuenta de consulta, `ldap-reader`, que usa Apache para buscar a los usuarios.

## 2. Herramientas

- **Vagrant** y **VirtualBox**: crean y ejecutan las máquinas virtuales.
- **Debian 12**: sistema operativo de las tres máquinas.
- **BIND9**: servidor DNS.
- **OpenLDAP** (`slapd` y `ldap-utils`): servidor de directorio y herramientas para consultarlo.
- **Apache** con los módulos `ldap` y `authnz_ldap`: autenticación contra LDAP.
- **Git y GitHub**: control de versiones.

## 3. Cómo ejecutar el proyecto

Hace falta tener Vagrant y VirtualBox. Cada máquina usa 2 GB de RAM.

```bash
git clone https://github.com/B-V-C/ldap-paso-a-paso.git
cd ldap-paso-a-paso
vagrant up
```

Vagrant crea las tres máquinas y ejecuta sus scripts de `provision/`: el DNS queda configurado y Apache instalado. OpenLDAP y la autenticación de Apache se configuran a mano, como explico en [DOCUMENTACION_INTEGRACION.md](DOCUMENTACION_INTEGRACION.md).

Los ficheros LDIF del directorio están en `files/ldif/`, y una copia de la configuración de Apache, sin la contraseña, en `files/apache/`.

## 4. Licencia

Este proyecto está bajo la licencia GNU General Public License v3.0.
