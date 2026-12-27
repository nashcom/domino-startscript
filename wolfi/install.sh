#!/bin/sh

# Builds the Domino on Wolfi file system. Called once from the dockerfile, so everything ends up in one layer.
# Runs with /bin/sh (busybox), because bash is only installed by this script.
#
# Expects:
#   $LINUX_PACKAGES  packages to install
#   /mnt/domino      file system of the Domino source image
#   /mnt/locale      the en_US.utf8 locale directory

set -e

SRC=/mnt/domino


header()
{
  echo
  echo "--------------------------------------------------------------------------------"
  echo "$@"
  echo "--------------------------------------------------------------------------------"
  echo
}


header "Installing Linux packages"

# Only for a source image with Borg or Domino Borg: SSH for remote repositories, FUSE to mount archives
if [ -e $SRC/usr/bin/borg ] || [ -e $SRC/usr/bin/nshborg ]; then
  LINUX_PACKAGES="$LINUX_PACKAGES openssh-client fuse3"
fi

# The base image pins glibc and others to exact versions in /etc/apk/world.
# Remove the pins, else "apk upgrade" cannot install the fixed versions.
sed -i 's/=.*//' /etc/apk/world

apk update
apk upgrade
apk add --no-cache $LINUX_PACKAGES


header "Creating user notes"

# Same IDs as in the source image
echo 'notes:x:1000:' >> /etc/group
echo 'notes:x:1000:1000:Domino:/home/notes:/bin/bash' >> /etc/passwd
echo 'notes:!::0:::::' >> /etc/shadow

mkdir -p /home/notes
chown 1000:1000 /home/notes
chmod 750 /home/notes

mkdir -p /etc/security
printf 'notes hard nofile 80000\nnotes soft nofile 80000\n' >> /etc/security/limits.conf


header "Copying Domino files"

# cp -a keeps owner, mode, links and file capabilities (bindsock)
mkdir -p /opt /local /etc/sysconfig /usr/lib/locale

cp -a $SRC/opt/. /opt/
cp -a $SRC/local/. /local/
cp -a $SRC/entrypoint.sh $SRC/healthcheck.sh /
cp -a $SRC/usr/bin/domino /usr/bin/domino
cp -a $SRC/usr/bin/domdiagcollect /usr/bin/domdiagcollect
cp -a $SRC/etc/sysconfig/rc_domino_config /etc/sysconfig/rc_domino_config
cp -a /mnt/locale /usr/lib/locale/en_US.utf8

# Optional add-ons are only present if the source image was built with them
for f in borg nshborg nshmailx; do
  if [ -e $SRC/usr/bin/$f ]; then
    echo "Add-on: $f"
    cp -a $SRC/usr/bin/$f /usr/bin/$f
  fi
done


header "Configuring"

# NSD runs gdb as notes. Without the capability gdb cannot attach where the host restricts ptrace (Yama)
setcap 'cap_sys_ptrace+ep' /usr/bin/gdb

# Read by nsd.sh
echo 'Wolfi' > /etc/issue

# Mount points below /local need full permissions on /local itself
chmod 777 /local

ln -s /healthcheck.sh /domino_docker_healthcheck.sh
ln -sf /usr/share/zoneinfo/Etc/UTC /etc/localtime
