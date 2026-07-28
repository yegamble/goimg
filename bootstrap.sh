#!/usr/bin/env bash
# Clone or update the two goimg component repositories into this meta-repo.
#
# Idempotent: clones a component if it is missing, otherwise fast-forward pulls.
# The ./goimg-datalayer and ./goimg-user directories are independent git
# checkouts and are git-ignored by this meta-repo.
set -euo pipefail

OWNER="${GOIMG_GH_OWNER:-yegamble}"
# goimg-user is currently a PRIVATE repo: cloning it needs git credentials with
# access. Environments without them (e.g. CI) can bootstrap a subset:
#   GOIMG_BOOTSTRAP_COMPONENTS="goimg-datalayer" ./bootstrap.sh
read -r -a COMPONENTS <<<"${GOIMG_BOOTSTRAP_COMPONENTS:-goimg-datalayer goimg-user}"

for r in "${COMPONENTS[@]}"; do
  if [ -d "$r/.git" ]; then
    echo "==> updating $r"
    git -C "$r" pull --ff-only
  elif [ -e "$r" ]; then
    echo "!!  $r exists but is not a git checkout — skipping (move it aside and re-run)." >&2
  else
    echo "==> cloning $r"
    git clone "https://github.com/$OWNER/$r.git" "$r"
  fi
done

cat <<'EOF'

Done. Next:
  docker compose --profile core up --build                        # backend api on http://localhost:8080
  cd goimg-user && yarn install && NEXT_PUBLIC_GOIMG_API_URL=http://localhost:8080 yarn dev
EOF
