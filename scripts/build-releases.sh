#!/usr/bin/env bash
set -Eeuo pipefail
umask 077
: "${GHCR_TOKEN:?}" "${GITHUB_ACTOR:?}" "${GITHUB_REPOSITORY:?}" "${RUNNER_TEMP:?}"
image="ghcr.io/${GITHUB_REPOSITORY,,}"
tmp="$(mktemp -d "${RUNNER_TEMP}/ssh-mcp-build.XXXXXX")"
smoke=""
export DOCKER_CONFIG="$tmp/docker"
mkdir -m 700 "$DOCKER_CONFIG"
cleanup() {
  if [[ -n "$smoke" ]]; then
    docker rm -f "$smoke" >/dev/null 2>&1 || true
  fi
  docker logout ghcr.io >/dev/null 2>&1 || true
  rm -rf -- "$tmp"
}
trap cleanup EXIT

releases="$(python3 scripts/discover.py)"
mapfile -t tags <<< "$releases"
publish="${PUBLISH:-true}"
if [[ "$publish" != true ]]; then
  # Test build: newest release only, forced through build+smoke, nothing pushed.
  tags=("${tags[${#tags[@]}-1]}")
  echo "Test build (publish=false): building ${tags[0]} only; no images will be pushed"
fi
printf '%s' "$GHCR_TOKEN" | docker login ghcr.io --username "$GITHUB_ACTOR" --password-stdin
unset GHCR_TOKEN

for tag in "${tags[@]}"; do
  [[ "$tag" =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]]
  version="${tag#v}"
  target="$image:$version"
  if [[ "$publish" == true ]] && docker manifest inspect "$target" >/dev/null 2>&1; then
    echo "Already published: $target"
    continue
  fi
  source_dir="$tmp/source-$version"
  git clone --depth 1 --single-branch --branch "$tag" \
    https://github.com/tufantunc/ssh-mcp.git "$source_dir"
  revision="$(git -C "$source_dir" rev-parse HEAD)"
  test "$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["version"])' "$source_dir/package.json")" = "$version"

  docker build --pull --platform linux/amd64 \
    --label "org.opencontainers.image.source=https://github.com/$GITHUB_REPOSITORY" \
    --label "org.opencontainers.image.revision=$revision" \
    --label "org.opencontainers.image.version=$version" \
    --label "org.opencontainers.image.url=https://github.com/tufantunc/ssh-mcp/releases/tag/$tag" \
    -t "$target" "$source_dir"

  docker run --rm --network none --cap-drop ALL --security-opt no-new-privileges \
    --entrypoint node "$target" -e \
    'if(process.getuid()!==65532 || require("./package.json").version!==process.argv[1]) process.exit(1)' "$version"

  smoke="ssh-mcp-ci-${GITHUB_RUN_ID:-local}-${GITHUB_RUN_ATTEMPT:-1}-${version//./-}"
  docker run -d --name "$smoke" --network none --cap-drop ALL \
    --security-opt no-new-privileges "$target" --transport=http --httpHost=127.0.0.1 \
    --httpPort=3000 --bearerToken=smoke-test-only-not-a-real-secret >/dev/null
  ready=false
  for attempt in {1..20}; do
    if docker exec "$smoke" node -e \
      'Promise.all([fetch("http://127.0.0.1:3000/health"),fetch("http://127.0.0.1:3000/status")]).then(([h,u])=>{if(h.status!==200||u.status!==401)process.exit(1);console.log("HTTP health and bearer denial passed")})' 2>/dev/null; then
      ready=true
      break
    fi
    sleep 1
  done
  if [[ "$ready" != true ]]; then
    docker logs --tail 40 "$smoke"
    exit 1
  fi
  docker rm -f "$smoke" >/dev/null
  smoke=""

  # A second check avoids replacing a tag that became available during the build.
  if [[ "$publish" == true ]]; then
    if ! docker manifest inspect "$target" >/dev/null 2>&1; then
      docker push "$target"
    fi
  else
    echo "Test build: $target built and smoke-tested, not pushed"
  fi
done

if [[ "$publish" == true ]]; then
  # Promote the highest stable release, including recovery if an earlier latest push failed.
  newest="${tags[${#tags[@]}-1]#v}"
  docker manifest inspect "$image:$newest" > "$tmp/current.json"
  if ! docker manifest inspect "$image:latest" > "$tmp/latest.json" 2>/dev/null ||
     ! cmp -s "$tmp/current.json" "$tmp/latest.json"; then
    docker pull "$image:$newest"
    docker tag "$image:$newest" "$image:latest"
    docker push "$image:latest"
  else
    echo "latest already points to $newest"
  fi
else
  echo "Test build: :latest not updated (publish=false)"
fi
