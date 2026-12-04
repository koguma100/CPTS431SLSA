# Stage 7 policy: image scan results.
#   conftest test trivy-image.json --namespace trivy
#
# Input is Trivy's JSON report for the pushed image (all severities).
# Stage 4 already fails on fixable HIGH/CRITICAL; this is the policy-as-code
# record of the rule "no CRITICAL CVEs", enforced again at the gate.
package trivy

import rego.v1

vulns contains v if {
	some r in input.Results
	some v in r.Vulnerabilities
}

fix(v) := object.get(v, "FixedVersion", "")

# Fail closed: an empty or wrong file must not pass the gate.
deny contains "input is not a Trivy JSON report (no SchemaVersion/ArtifactName)" if {
	not input.SchemaVersion
}

deny contains "input is not a Trivy JSON report (no SchemaVersion/ArtifactName)" if {
	not input.ArtifactName
}

deny contains msg if {
	some v in vulns
	v.Severity == "CRITICAL"
	fix(v) != ""
	msg := sprintf("%s: %s %s is CRITICAL, fixed in %s", [v.VulnerabilityID, v.PkgName, v.InstalledVersion, fix(v)])
}

# No fix exists yet: nothing the build can do, but it must be visible.
warn contains msg if {
	some v in vulns
	v.Severity == "CRITICAL"
	fix(v) == ""
	msg := sprintf("%s: %s %s is CRITICAL with no fix available", [v.VulnerabilityID, v.PkgName, v.InstalledVersion])
}
