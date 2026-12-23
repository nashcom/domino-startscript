#!/bin/bash
# Build Domino on a Wolfi base from an existing Domino container image

SCRIPT_DIR=$(dirname "$(readlink -f "$0")")
IMAGE_NAME=nashcom/domino:wolfi
DOMINO_IMAGE=hclcom/domino:latest
BUILD_OPTIONS=
CHECK_ONLY=

# Optional local settings: DOMINO_IMAGE and IMAGE_NAME. Command line options win
if [ -r "$SCRIPT_DIR/build.cfg" ]; then
  . "$SCRIPT_DIR/build.cfg"
fi


header()
{
  echo
  echo "--------------------------------------------------------------------------------"
  echo "$@"
  echo "--------------------------------------------------------------------------------"
  echo
}


usage()
{
  echo
  echo "Usage: $(basename "$0") [options]"
  echo
  echo "-from=<image>   Domino image to take the files from (default: $DOMINO_IMAGE)"
  echo "-image=<name>   Name of the image to build (default: $IMAGE_NAME)"
  echo "-pull           Pull a newer Wolfi base image"
  echo "-nocache        Build without cache"
  echo "-check          Only check the existing image"
  echo
}


show_image_info()
{
  header "Image"

  local SIZE=$(docker image inspect --format '{{.Size}}' "$IMAGE_NAME")

  echo "Image name : $IMAGE_NAME"
  echo "Created    : $(docker image inspect --format '{{.Created}}' "$IMAGE_NAME")"

  if [ -n "$BUILD_SECONDS" ]; then
    echo "Build time : $BUILD_SECONDS seconds"
  fi

  echo "Size       : $(numfmt --to=si --suffix=B "$SIZE")"
  echo
}


check_image()
{
  header "Checking $IMAGE_NAME"

  docker run --rm -i --entrypoint /bin/bash "$IMAGE_NAME" -s <<'EOF'
id
getcap /opt/hcl/domino/notes/latest/linux/bindsock
ls -ld /local /local/*

BIN=/opt/hcl/domino/notes/latest/linux
export LD_LIBRARY_PATH=$BIN:$BIN/jvm/lib:$BIN/jvm/lib/server

echo
echo "Missing shared libraries:"

find "$BIN" -type f \( -perm -u+x -o -name '*.so*' \) | while read -r FILE; do
  /lib64/ld-linux-x86-64.so.2 --list "$FILE" 2>/dev/null | awk '/not found/ {print $1}'
done | sort | uniq -c

echo
echo "Missing commands used by the scripts:"

for CMD in awk bash cat cut date df file find grep gdb gzip hostname kill less lsof netstat ps readlink sed stat tar tail tput tr uname unzip which xargs envsubst flock ipcs ipcrm su setsid nohup pgrep locale whereis ss; do
  command -v "$CMD" >/dev/null 2>&1 || echo "  $CMD"
done
EOF
}


for a in "$@"; do
  case "$a" in
    -from=*)
      DOMINO_IMAGE="${a#*=}"
      ;;
    -image=*)
      IMAGE_NAME="${a#*=}"
      ;;
    -pull)
      BUILD_OPTIONS="$BUILD_OPTIONS --pull"
      ;;
    -nocache)
      BUILD_OPTIONS="$BUILD_OPTIONS --no-cache"
      ;;
    -check)
      CHECK_ONLY=1
      ;;
    -h|-help|--help)
      usage
      exit 0
      ;;
    *)
      echo "Invalid option: $a"
      usage
      exit 1
      ;;
  esac
done

if [ -z "$CHECK_ONLY" ]; then

  if ! docker image inspect "$DOMINO_IMAGE" >/dev/null 2>&1; then
    echo "Domino image not found: $DOMINO_IMAGE"
    exit 1
  fi

  header "Building $IMAGE_NAME from $DOMINO_IMAGE"

  SECONDS=0

  # COPY does not take over image labels. The automation test reads them to know version and add-ons
  LABEL_OPTIONS=()

  while IFS= read -r LABEL; do
    # Only take key=value lines. This skips continuation lines of multi line labels
    if [[ "$LABEL" =~ ^[A-Za-z0-9._-]+= ]] && [[ "$LABEL" != org.opencontainers.* ]]; then
      LABEL_OPTIONS+=(--label "$LABEL")
    fi
  done < <(docker image inspect --format '{{range $k, $v := .Config.Labels}}{{$k}}={{$v}}{{println}}{{end}}' "$DOMINO_IMAGE")

  # The copied label names the base of the source image. The last label wins
  LABEL_OPTIONS+=(--label "DominoContainer.baseimage=cgr.dev/chainguard/wolfi-base:latest")

  docker buildx build --progress=plain --load $BUILD_OPTIONS "${LABEL_OPTIONS[@]}" --build-arg DOMINO_IMAGE="$DOMINO_IMAGE" -t "$IMAGE_NAME" -f "$SCRIPT_DIR/dockerfile" "$SCRIPT_DIR" || exit 1

  BUILD_SECONDS=$SECONDS
fi

check_image
show_image_info
