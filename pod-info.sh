{
  printf 'NAMESPACE/POD CPU CPU_REQ CPU_LIM MEM MEM_REQ MEM_LIM\n'

  kubectl get pods -A -o json |
  jq -r '
    def cpu_m:
      if . == null then 0
      else tostring |
        if endswith("m") then (.[:-1] | tonumber)
        elif endswith("n") then (.[:-1] | tonumber) / 1000000
        elif endswith("u") then (.[:-1] | tonumber) / 1000
        else tonumber * 1000
        end
      end;

    def mem_mi:
      if . == null then 0
      else tostring |
        if endswith("Ki") then (.[:-2] | tonumber) / 1024
        elif endswith("Mi") then (.[:-2] | tonumber)
        elif endswith("Gi") then (.[:-2] | tonumber) * 1024
        elif endswith("Ti") then (.[:-2] | tonumber) * 1048576
        elif endswith("k")  then (.[:-1] | tonumber) / 1024
        elif endswith("M")  then (.[:-1] | tonumber) * 1000000 / 1048576
        elif endswith("G")  then (.[:-1] | tonumber) * 1000000000 / 1048576
        else tonumber / 1048576
        end
      end;

    .items[] |
    [
      "\(.metadata.namespace)/\(.metadata.name)",

      ([.spec.containers[] | .resources.requests.cpu // null]
        | map(select(. != null) | cpu_m)
        | if length == 0 then "-" else ((add | round | tostring) + "m") end),

      ([.spec.containers[] | .resources.limits.cpu // null]
        | map(select(. != null) | cpu_m)
        | if length == 0 then "-" else ((add | round | tostring) + "m") end),

      ([.spec.containers[] | .resources.requests.memory // null]
        | map(select(. != null) | mem_mi)
        | if length == 0 then "-" else ((add | round | tostring) + "Mi") end),

      ([.spec.containers[] | .resources.limits.memory // null]
        | map(select(. != null) | mem_mi)
        | if length == 0 then "-" else ((add | round | tostring) + "Mi") end)
    ] |
    @tsv
  ' |
  sort > /tmp/pod-resources.txt

  kubectl top pod -A --no-headers |
  awk '
    {
      usage[$1 "/" $2] = $3 " " $4
    }

    END {
      while ((getline line < "/tmp/pod-resources.txt") > 0) {
        split(line, r, "\t")
        key = r[1]

        split(usage[key], u, " ")

        printf "%-45s %-8s %-9s %-9s %-9s %-10s %-10s\n",
          key,
          (u[1] != "" ? u[1] : "-"),
          r[2],
          r[3],
          (u[2] != "" ? u[2] : "-"),
          r[4],
          r[5]
      }

      close("/tmp/pod-resources.txt")
    }
  '

  rm -f /tmp/pod-resources.txt
} | column -t