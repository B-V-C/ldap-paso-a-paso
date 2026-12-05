# Integración de Apache con LDAP paso a paso

Autor: Borja Valdearenas Cano

## 1. Introducción

En esta práctica monto un servidor de directorio con OpenLDAP, organizo en él usuarios y grupos con ficheros LDIF y hago que Apache valide el acceso a una carpeta privada de la web contra ese directorio. Solo pueden entrar los usuarios del grupo `webusers`.

En este documento voy contando cada paso con sus comprobaciones. Al final explico en detalle la configuración de Apache: la URL LDAP, la cuenta de consulta, el filtro y la autorización por grupo.

El enunciado habla de un fichero `DOCUMENTACION.md` en un apartado y de `DOCUMENTACION_INTEGRACION.md` en los entregables. He usado este último nombre, que es el que aparece en lo que hay que entregar.

## 2. Infraestructura con Vagrant

### 2.1. Máquinas

El `Vagrantfile` define las tres máquinas de la tabla del enunciado, todas con `debian/bookworm64` en la red privada `192.168.57.0/24`:

| Máquina | Nombre | IP | Función |
| --- | --- | --- | --- |
| `dns` | `dns.borja.test` | `192.168.57.5` | Servidor DNS (BIND9) |
| `negocio` | `negocio.borja.test` | `192.168.57.7` | Servidor web (Apache) |
| `ldap` | `ldap.borja.test` | `192.168.57.8` | Servidor de directorio (OpenLDAP) |

Les di 2 GB de memoria a las tres desde el principio. En la práctica anterior, con la memoria por defecto, `apt` y las actualizaciones del núcleo se quedaban sin RAM y el sistema mataba los procesos.

```ruby
  config.vm.provider "virtualbox" do |vb|
    vb.memory = 2048
  end
```

Commit: `feat: añadido Vagrantfile con MV LDAP`. Antes subí un `.gitignore` con la carpeta `.vagrant/`, que guarda las claves privadas de las máquinas.

### 2.2. Provisión con bash

Cada máquina tiene su script en `provision/`:

- `dns.sh`: instala `bind9` y `bind9-dnsutils`, copia la configuración de `files/dns/`, comprueba la configuración y las zonas con `named-checkconf` y `named-checkzone`, y reinicia BIND. Empieza con `set -xeu`, así que si algo falla se para antes de reiniciar.
- `negocio.sh`: instala `apache2` y `curl`, y deja Apache arrancado. Los módulos de LDAP para Apache vienen con el paquete `apache2`; los activo más adelante.
- `ldap.sh`: solo actualiza la lista de paquetes. OpenLDAP se instala a mano, porque `slapd` hace preguntas durante la instalación (dominio, organización, contraseña).

### 2.3. DNS

La configuración del DNS es la de la práctica anterior, con un registro nuevo para la máquina `ldap`:

```text
ldap     IN A      192.168.57.8
```

Y su PTR en la zona inversa:

```text
8   IN PTR  ldap.borja.test.
```

Comprobé que el DNS resuelve el nombre y la IP del servidor LDAP:

```bash
vagrant ssh dns -c "dig @127.0.0.1 ldap.borja.test +short; dig @127.0.0.1 -x 192.168.57.8 +short"
```

![DNS resolviendo ldap.borja.test](doc/img/01-dns-ldap.png)

Commits: uno para la configuración del DNS y otro para los scripts de provisión.

## 3. Instalación de OpenLDAP

En la máquina `ldap`:

```bash
vagrant ssh ldap
```

```bash
sudo apt update
```

```bash
sudo apt install -y slapd ldap-utils
```

`slapd` es el servidor de OpenLDAP (el proceso que atiende las peticiones) y `ldap-utils` trae las herramientas cliente: `ldapsearch`, `ldapadd`, `ldapmodify`, `ldapwhoami`... Durante la instalación pide la contraseña del administrador del directorio; puse la que indica el enunciado.

![Instalación de slapd](doc/img/02-slapd-instalado.png)

Al instalarse, `slapd` crea un directorio con un dominio por defecto, así que lo reconfiguré:

```bash
sudo dpkg-reconfigure slapd
```

| Pregunta | Respuesta |
| --- | --- |
| Omitir la configuración del servidor OpenLDAP | No |
| Nombre del dominio DNS | `borja.test` |
| Nombre de la organización | `Empresa S.A.` |
| Contraseña del administrador | La del enunciado |
| Eliminar la base de datos al purgar slapd | No |
| Mover la base de datos antigua | Sí |

![Dominio en dpkg-reconfigure](doc/img/03-dpkg-reconfigure.png)

A partir del dominio, `slapd` crea la base del árbol: cada parte del dominio se convierte en un `dc` (*domain component*), así que `borja.test` da `dc=borja,dc=test`. El administrador del directorio es `cn=admin,dc=borja,dc=test`.

### 3.1. Comprobación de la base

```bash
sudo ldapsearch -Q -LLL -Y EXTERNAL -H ldapi:/// -b "dc=borja,dc=test"
```

- `-H ldapi:///`: se conecta por un socket local de la propia máquina, no por la red.
- `-Y EXTERNAL`: se autentica con el usuario del sistema; con `sudo` soy `root` y OpenLDAP me da permisos de administrador.
- `-Q` y `-LLL`: sin mensajes de autenticación y con la salida en LDIF limpio.
- `-b`: la base desde la que busca.

La primera vez salió `o: Empresa S.A`, sin el punto final: al escribir el nombre de la organización se me quedó fuera. Lo corregí modificando la entrada con `ldapmodify`, autenticado como administrador:

```bash
ldapmodify -x -D "cn=admin,dc=borja,dc=test" -W <<EOF
dn: dc=borja,dc=test
changetype: modify
replace: o
o: Empresa S.A.
EOF
```

`changetype: modify` y `replace: o` indican que se modifica la entrada y se sustituye el valor del atributo `o`. Respondió `modifying entry "dc=borja,dc=test"`.

![Base del árbol](doc/img/04-ldapsearch-base.png)

Ahora sale `o: Empresa S.A.`. El atributo `o` aparece al final porque al sustituirlo OpenLDAP lo vuelve a guardar al final; en LDAP el orden de los atributos no importa. En el enunciado sale `o: tunombre.test`, pero a mí me aparece el nombre de la organización que puse en `dpkg-reconfigure`.

## 4. Estructura del árbol de directorio (DIT)

Los ficheros LDIF (*LDAP Data Interchange Format*) están en `files/ldif/`. Dentro de la máquina los leo desde `/vagrant/files/ldif/`, que es la carpeta del proyecto compartida por Vagrant.

### 4.1. Unidades organizativas

`unidades_organizativas.ldif` crea dos OU, que funcionan como carpetas del árbol: `Usuarios` para las personas y `Grupos` para los grupos.

```text
dn: ou=Usuarios,dc=borja,dc=test
objectClass: organizationalUnit
ou: Usuarios

dn: ou=Grupos,dc=borja,dc=test
objectClass: organizationalUnit
ou: Grupos
```

La línea en blanco separa una entrada de otra.

```bash
ldapadd -x -D "cn=admin,dc=borja,dc=test" -W -f /vagrant/files/ldif/unidades_organizativas.ldif
```

`-x -D ... -W` es una autenticación simple como administrador, pidiendo la contraseña. En el enunciado el comando sale partido en dos líneas, con la ruta del fichero en la segunda; hay que escribirlo en una sola.

![OUs añadidas](doc/img/05-ldapadd-ous.png)

### 4.2. Grupo webusers

`grupos.ldif` crea el grupo de los usuarios que pueden entrar en la zona privada de la web:

```text
dn: cn=webusers,ou=Grupos,dc=borja,dc=test
objectClass: posixGroup
cn: webusers
gidNumber: 2000
memberUid: jdoe
```

Es un `posixGroup`, un grupo al estilo de Linux con su número (`gidNumber`). `memberUid` guarda el nombre del usuario como texto, no un enlace a su entrada, por eso se puede crear el grupo antes de que exista `jdoe`.

```bash
ldapadd -x -D "cn=admin,dc=borja,dc=test" -W -f /vagrant/files/ldif/grupos.ldif
```

![Grupo añadido](doc/img/06-ldapadd-grupo.png)

Commit: `feat(ldap): agregadas OUs y grupo posix webusers`.

## 5. Usuario de prueba

### 5.1. Contraseña cifrada

La contraseña del usuario no se guarda en claro, sino su hash. Lo generé con `slappasswd`, con la contraseña de prueba que indica el enunciado:

```bash
sudo slappasswd
```

![Hash con slappasswd](doc/img/07-slappasswd.png)

El resultado empieza por `{SSHA}`: SHA-1 con una *salt* aleatoria, por eso cada vez sale un hash distinto. La primera vez que lo copié se me quedó fuera el último carácter; un hash `{SSHA}` tiene siempre 32 caracteres después de `{SSHA}`, y con uno menos la contraseña no habría funcionado.

### 5.2. El usuario jdoe

`usuarios.ldif`:

```text
dn: uid=jdoe,ou=Usuarios,dc=borja,dc=test
objectClass: inetOrgPerson
objectClass: posixAccount
objectClass: shadowAccount
cn: John Doe
sn: Doe
uid: jdoe
uidNumber: 1001
gidNumber: 2000
homeDirectory: /home/jdoe
loginShell: /bin/bash
mail: jdoe@borja.test
userPassword: {SSHA}...
```

Cada `objectClass` aporta atributos: `inetOrgPerson` los datos de la persona (`cn`, `sn`, `mail`), `posixAccount` los de la cuenta de Linux (`uidNumber`, `gidNumber`, `homeDirectory`, `loginShell`) y `shadowAccount` los de la contraseña al estilo Linux. Su `gidNumber` es el de `webusers`. Cambié el correo del enunciado a mi dominio.

```bash
ldapadd -x -D "cn=admin,dc=borja,dc=test" -W -f /vagrant/files/ldif/usuarios.ldif
```

![Usuario añadido](doc/img/08-ldapadd-usuario.png)

Commit: `feat(ldap): añadido usuario jdoe con contraseña cifrada`. En el repositorio se sube el hash, no la contraseña.

### 5.3. Autenticación con ldapwhoami

`ldapwhoami` hace un *bind*: inicia sesión en el directorio con un DN y una contraseña, y responde con quién se ha entrado.

```bash
ldapwhoami -x -D "uid=jdoe,ou=Usuarios,dc=borja,dc=test" -W
```

Con la contraseña correcta:

![ldapwhoami correcto](doc/img/09-ldapwhoami-ok.png)

Responde con el DN de `jdoe`: LDAP ha comprobado la contraseña contra el hash. Con una contraseña equivocada:

![ldapwhoami con contraseña incorrecta](doc/img/10-ldapwhoami-error.png)

`ldap_bind: Invalid credentials (49)`: el 49 es el código de LDAP para credenciales no válidas.

### 5.4. Árbol completo

```bash
sudo ldapsearch -Q -LLL -Y EXTERNAL -H ldapi:/// -b "dc=borja,dc=test" dn
```

Con `dn` al final solo muestra el nombre de cada entrada, así se ve el árbol de un vistazo:

![Árbol completo](doc/img/11-ldapsearch-arbol.png)

Salen la base, las dos OU, el grupo y el usuario.

## 6. Cuenta de consulta ldap-reader

Apache necesita buscar a los usuarios en el directorio, y para eso no se debe usar el administrador, que puede modificarlo todo. Creé una cuenta de servicio que solo lee. `ldap-reader.ldif`:

```text
dn: cn=ldap-reader,dc=borja,dc=test
objectClass: organizationalRole
objectClass: simpleSecurityObject
cn: ldap-reader
description: Cuenta de consulta LDAP para Apache
userPassword: {SSHA}...
```

- Va directamente bajo la base y no en `ou=Usuarios`, porque no es una persona.
- `organizationalRole` representa un rol, no una persona, así que no necesita apellido ni cuenta de Linux.
- `simpleSecurityObject` es la clase que le permite tener `userPassword` para poder iniciar sesión.

El hash lo generé con `slappasswd` y la contraseña que indica el enunciado. La contraseña en claro no está en ningún fichero del repositorio.

```bash
ldapadd -x -D "cn=admin,dc=borja,dc=test" -W -f /vagrant/files/ldif/ldap-reader.ldif
```

![ldap-reader añadido](doc/img/12-ldapadd-reader.png)

Comprobé que puede hacer las dos búsquedas que necesita Apache. Buscar al usuario:

```bash
ldapsearch -x -D "cn=ldap-reader,dc=borja,dc=test" -W -b "ou=Usuarios,dc=borja,dc=test" "(&(objectClass=inetOrgPerson)(uid=jdoe))" dn uid
```

![ldap-reader encuentra a jdoe](doc/img/13-reader-busca-usuario.png)

El filtro `(&(objectClass=inetOrgPerson)(uid=jdoe))` busca entradas que sean personas y cuyo `uid` sea `jdoe`; el `&` es un Y lógico. Da `result: 0 Success` con una entrada.

Y leer el grupo:

```bash
ldapsearch -x -D "cn=ldap-reader,dc=borja,dc=test" -W -b "cn=webusers,ou=Grupos,dc=borja,dc=test" "(objectClass=posixGroup)" cn memberUid
```

![ldap-reader lee el grupo](doc/img/14-reader-lee-grupo.png)

Ve `memberUid: jdoe`, que es lo que Apache necesita para comprobar la pertenencia al grupo.

Estas búsquedas funcionan con las ACL que trae Debian por defecto. Como dice el enunciado, esas ACL no limitan la lectura solo a esta cuenta, así que no son una configuración de mínimo privilegio para producción. Lo que sí cumple `ldap-reader` es que no tiene permisos de escritura.

Commit: `feat(ldap): añadida la cuenta de consulta ldap-reader para Apache`.

## 7. Configuración de Apache

### 7.1. Carpeta privada

En la máquina `negocio` creé el recurso que se protege:

```bash
sudo install -d /var/www/html/privado
```

```bash
echo 'Acceso validado mediante LDAP.' | sudo tee /var/www/html/privado/index.html
```

Uso `tee` con `sudo` porque `/var/www/html` es de `root`; con `sudo echo ... >` fallaría, porque la redirección la hace mi usuario.

### 7.2. Fichero ldap-auth.conf

`/etc/apache2/conf-available/ldap-auth.conf`, con la contraseña sustituida por un marcador:

```apache
# Solo para pruebas
<Location "/privado">
    AuthType Basic
    AuthName "Acceso LDAP"
    AuthBasicProvider ldap
    AuthLDAPURL "ldap://192.168.57.8:389/ou=Usuarios,dc=borja,dc=test?uid?sub?(objectClass=inetOrgPerson)"
    AuthLDAPBindDN "cn=ldap-reader,dc=borja,dc=test"
    AuthLDAPBindPassword "CONTRASEÑA_DE_LDAP_READER"
    AuthLDAPGroupAttribute memberUid
    AuthLDAPGroupAttributeIsDN off
    Require ldap-group cn=webusers,ou=Grupos,dc=borja,dc=test
</Location>
```

El fichero real tiene la contraseña de `ldap-reader` en claro, así que no está en el repositorio. Subí una copia con un marcador en `files/apache/ldap-auth.conf.example`.

**Autenticación básica**

- `<Location "/privado">`: todo lo de dentro se aplica solo a esa ruta.
- `AuthType Basic` y `AuthName`: el cliente tiene que enviar usuario y contraseña. `AuthName` es el texto que aparece al pedirlos (el *realm*).
- `AuthBasicProvider ldap`: las credenciales se comprueban contra LDAP.

**La URL LDAP**

`ldap://192.168.57.8:389/ou=Usuarios,dc=borja,dc=test?uid?sub?(objectClass=inetOrgPerson)` tiene cuatro partes:

| Parte | Valor | Qué significa |
| --- | --- | --- |
| Servidor | `ldap://192.168.57.8:389` | El servidor LDAP y su puerto. Uso la IP porque `negocio` no consulta mi DNS. |
| Base | `ou=Usuarios,dc=borja,dc=test` | Dónde empieza la búsqueda. |
| Atributo | `uid` | El atributo que se compara con el usuario que escribe el cliente. |
| Alcance y filtro | `sub` y `(objectClass=inetOrgPerson)` | Busca en la OU y en todo lo que cuelga de ella, solo entre personas. |

**La cuenta de consulta**

- `AuthLDAPBindDN` y `AuthLDAPBindPassword`: Apache entra en el directorio como `ldap-reader`, busca el DN del usuario con la URL y el filtro, y después hace un *bind* con ese DN y la contraseña que ha enviado el cliente. Si el *bind* funciona, el usuario está autenticado.

**La autorización por grupo**

- `Require ldap-group cn=webusers,ou=Grupos,dc=borja,dc=test`: solo entran los miembros de `webusers`.
- `AuthLDAPGroupAttribute memberUid`: la pertenencia se comprueba con el atributo `memberUid` del grupo.
- `AuthLDAPGroupAttributeIsDN off`: `memberUid` guarda el nombre del usuario (`jdoe`) y no su DN, así que Apache compara con el nombre.

### 7.3. Activación

```bash
sudo chmod 600 /etc/apache2/conf-available/ldap-auth.conf
```

```bash
sudo a2enmod ldap authnz_ldap
```

```bash
sudo a2enconf ldap-auth
```

```bash
sudo apache2ctl configtest
```

- `chmod 600`: solo `root` puede leer el fichero, porque tiene la contraseña de `ldap-reader`.
- `ldap` es el módulo que se conecta al servidor LDAP y `authnz_ldap` el que autentica y autoriza con él.
- `apache2ctl configtest` comprueba la configuración antes de aplicarla.

![Configuración de Apache correcta](doc/img/15-apache-configtest.png)

`a2enmod` pedía `systemctl restart apache2` y `a2enconf`, `systemctl reload apache2`. El enunciado pone `reload`, pero como había activado módulos nuevos hice un `restart`, que cubre los dos casos:

```bash
sudo systemctl restart apache2
```

## 8. Pruebas de acceso

### 8.1. Acceso autorizado

Desde `negocio`, que tiene `curl`:

```bash
curl -i -u jdoe http://192.168.57.7/privado/
```

Con la contraseña correcta de `jdoe`:

![Acceso correcto](doc/img/16-curl-acceso-ok.png)

`HTTP/1.1 200 OK` y la página `Acceso validado mediante LDAP.`. `-u` envía el usuario y pide la contraseña, y `-i` muestra las cabeceras de la respuesta.

### 8.2. Contraseña incorrecta

La misma prueba con una contraseña equivocada:

![Contraseña incorrecta](doc/img/17-curl-acceso-error.png)

`HTTP/1.1 401 Unauthorized`, con la cabecera `WWW-Authenticate: Basic realm="Acceso LDAP"`, que es el `AuthName` de la configuración.

### 8.3. Usuario válido fuera del grupo

El enunciado dice que un usuario LDAP válido que no pertenezca a `webusers` tampoco debe poder entrar. Para comprobarlo creé otro usuario, `asmith`, en `usuario_sin_grupo.ldif`: igual que `jdoe`, con la misma contraseña que `jdoe`, pero con `gidNumber: 3000` y sin estar en el `memberUid` de `webusers`.

Su contraseña es correcta:

![asmith se autentica en LDAP](doc/img/18-asmith-whoami.png)

Y aun así Apache no le deja entrar:

```bash
curl -i -u asmith http://192.168.57.7/privado/
```

![asmith rechazado](doc/img/19-curl-asmith-401.png)

Commit: `feat(ldap): añadido usuario asmith fuera de webusers para probar la autorización`.

### 8.4. Autenticación y autorización en el log de Apache

Desde `curl` los dos rechazos son un `401` idéntico. El log de Apache dice el motivo de cada uno:

```bash
sudo tail -n 5 /var/log/apache2/error.log
```

![Log de Apache](doc/img/20-apache-log.png)

- `jdoe`: `authentication failure ... Password Mismatch`. Falla la **autenticación**: la contraseña no corresponde al usuario.
- `asmith`: `authorization failure`. La autenticación ha ido bien, pero falla la **autorización**: no tiene permiso porque no está en `webusers`.

Apache hace las dos comprobaciones por separado: primero quién eres y después qué puedes hacer. También se ve el reinicio de Apache de cuando activé los módulos.

## 9. Seguridad

- Esta práctica usa HTTP y LDAP sin TLS para centrarse en la integración, como indica el enunciado. Con autenticación básica, la contraseña viaja por la red solo codificada en Base64, no cifrada, igual que el *bind* de LDAP por el puerto 389. En producción habría que usar HTTPS y LDAPS o StartTLS.
- Ni en el repositorio ni en esta documentación hay contraseñas en claro: los LDIF solo tienen hashes `{SSHA}`, y la configuración de Apache se sube con un marcador en lugar de la contraseña de `ldap-reader`.
- Apache no usa el administrador del directorio, sino una cuenta que solo consulta.

## 10. Conclusiones

He montado un directorio OpenLDAP con su estructura de unidades organizativas, un grupo, usuarios con contraseña cifrada y una cuenta de consulta, todo cargado con ficheros LDIF que están en el repositorio. Después he hecho que Apache autentique contra ese directorio y autorice por grupo.

Lo que más me ha servido entender:

- La estructura del árbol: el DN de cada entrada y cómo las `objectClass` deciden qué atributos puede tener.
- La diferencia entre el *bind* como administrador para añadir entradas, como `ldap-reader` para buscar y como el propio usuario para comprobar su contraseña.
- Cómo Apache usa la URL LDAP para encontrar al usuario, y que autenticación y autorización son dos pasos distintos: `asmith` tiene una contraseña correcta y aun así no puede entrar.

Cada paso está en su commit, con mensajes del estilo `feat:` y `docs:` como en el enunciado.
