# pgTAP output in unaligned, tuples-only psql mode. Require a complete plan,
# sequential successful assertion numbers, and no failures or bailout.
{
  sub(/^[[:space:]]+/, ""); sub(/[[:space:]]+$/, "")
  if (/^1\.\.[1-9][0-9]*$/) {
    plans++; plan=substr($0,4)+0; next
  }
  if (/^(not ok|Bail out!)/) bad=1
  if (/^ok [0-9]+([[:space:]]|$)/) {
    split($0,parts,/[[:space:]]+/)
    count++
    if (parts[2]+0!=count) bad=1
  }
}
END { if (bad || plans!=1 || count!=plan || count==0) exit 1 }
