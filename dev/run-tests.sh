#!/usr/bin/env bash
# Plugin-Tests gegen ein frisches Redmine (Standard 7.0).
# Aufruf: dev/run-tests.sh                 REDMINE_VERSION=6.1 dev/run-tests.sh
#         WITH_MCP=1 dev/run-tests.sh      mit redmine_mcp_plugin (MCP-Werkzeuge)
#         WITH_WORK_HOURS=1 dev/run-tests.sh   mit dem Plugin Work Hours aus dem Nachbarordner
#                                          (../redmine-work-hours oder WORK_HOURS_DIR)
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
version="${REDMINE_VERSION:-7.0}"
# Getesteter Stand von https://github.com/joaoperfig/redmine_mcp_plugin
mcp_ref="${MCP_PLUGIN_REF:-37bbc88d1a0de5df90eb8e52c05ae144de0fe214}"
if [[ -n "${WITH_MCP:-}" ]]; then
  image="redmine-team-planning-test:$version-mcp"
  build_args=(--build-arg "MCP_PLUGIN_REF=$mcp_ref")
else
  image="redmine-team-planning-test:$version"
  build_args=()
fi

docker build --quiet --build-arg "REDMINE_VERSION=$version" ${build_args[@]+"${build_args[@]}"} -t "$image" -f "$root/dev/Dockerfile.test" "$root/dev" >/dev/null

mounts=()
if [[ -n "${WITH_WORK_HOURS:-}" ]]; then
  mounts=(-v "${WORK_HOURS_DIR:-$root/../redmine-work-hours}:/usr/src/redmine/plugins/redmine_work_hours:ro")
fi

docker run --rm \
  -v "$root:/usr/src/redmine/plugins/redmine_team_planning:ro" \
  ${mounts[@]+"${mounts[@]}"} \
  -e RAILS_ENV=test \
  "$image" \
  sh -c "bin/rails redmine:plugins:migrate NAME=redmine_team_planning >/dev/null && bin/rails redmine:plugins:test NAME=redmine_team_planning"
