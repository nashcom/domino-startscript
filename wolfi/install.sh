#!/bin/sh

# Builds the Domino on Wolfi file system. Called once from the dockerfile, so everything ends up in one layer.
# Runs with /bin/sh (busybox), because bash is only installed by this script.
#
# Expects:
#   $LINUX_PACKAGES  packages to install
#   /mnt/domino      file system of the Domino source image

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

# The English locale package has all en_* locales. Keep en_US only and remove the package again
apk add --no-cache glibc-locale-en
mv /usr/lib/locale/en_US.utf8 /tmp/en_US.utf8
apk del glibc-locale-en
mkdir -p /usr/lib/locale
mv /tmp/en_US.utf8 /usr/lib/locale/en_US.utf8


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
mkdir -p /opt /local /etc/sysconfig

cp -a $SRC/opt/. /opt/
cp -a $SRC/local/. /local/
cp -a $SRC/entrypoint.sh $SRC/healthcheck.sh /
cp -a $SRC/usr/bin/domino /usr/bin/domino
cp -a $SRC/usr/bin/domdiagcollect /usr/bin/domdiagcollect
cp -a $SRC/etc/sysconfig/rc_domino_config /etc/sysconfig/rc_domino_config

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

# "apk update" leaves the package index behind
rm -rf /var/cache/apk/*


header "Checking SUID and SGID files"

# No file in this image needs SUID or SGID. Packages like util-linux (wall) and fuse3 (fusermount3) set them
echo "Removing the permissions from:"
find / -xdev -type f -perm /6000 -print -exec chmod ug-s {} \;

REMAINING=$(find / -xdev -type f -perm /6000)

if [ -n "$REMAINING" ]; then
  echo "Error: Files with SUID or SGID left in the image:"
  echo "$REMAINING"
  exit 1
fi

echo "No SUID or SGID files in the image"
