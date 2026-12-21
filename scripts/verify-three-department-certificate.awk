# Require each result block to preserve the parameter/value/method/approver association.
BEGIN {
  if (approver=="") approver="Synthetic QA"
  # SQL fixture records 40.0; HTTP entry records 40. Preserve each entered representation.
  if (calcium_display=="") calcium_display="40.0"
  expected["Calcium (Ca) - measured"]="Result: " calcium_display " mg/L"
  expected["Iron (Fe) - measured"]="Result: 0.5 mg/L"
  expected["Total coliform (TC) - measured"]="Result: 12 CFU/100mL"
}
{
  gsub(/\f/, ""); sub(/^[[:space:]]+/, ""); sub(/[[:space:]]+$/, "")
  if ($0 in expected) {
    if (state || seen[$0]++) bad=1
    label=$0; state=1; next
  }
  if (/^Result:/) {
    if (state!=1 || $0!=expected[label]) {
      printf "Synthetic certificate result mismatch for %s at line %d\n", label, NR > "/dev/stderr"
      bad=1
    }
    state=2; values++; next
  }
  if (/^Recorded analysis date:/ && analysis_date!="") {
    expected_date=(label=="Calcium (Ca) - measured" ? analysis_date : "Not recorded")
    if (state!=2 || date_seen[label]++ || $0!="Recorded analysis date: " expected_date) bad=1
    dates++; next
  }
  if (/^MDL:/) {
    if (state!=2 || $0 !~ /^MDL: 0(\.0+)? \| LOQ: 0(\.0+)? \| Method: SYN-M$/) bad=1
    state=3; next
  }
  if (/^Approved by:/) {
    if (state!=3 || index($0,"Approved by: " approver " | ")!=1 || $0 !~ /[0-9][0-9]:[0-9][0-9]:[0-9][0-9](\.[0-9]+)? WAT$/) bad=1
    state=0; approvals++; next
  }
}
END { if (bad || state || values!=3 || approvals!=3 || length(seen)!=3 || (analysis_date!="" && dates!=3)) exit 1 }
