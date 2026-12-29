"""Says in a few lines how the tests went. sum-up-tests.py <tests.xcresult>"""

import json
import os
import subprocess
import sys

answer = subprocess.run(["xcrun", "xcresulttool", "get", "test-results", "summary", "--path", sys.argv[1]], capture_output=True, text=True)
if answer.returncode:
    sys.exit("There are no results. The tests could not be built, or did not start.")
result = json.loads(answer.stdout)
lines = [f"## Tests: {result['passedTests']} passed, {result['failedTests']} failed, {result['skippedTests']} skipped", ""]
lines += [f"- ❌ {failure['testIdentifierString']}: {failure['failureText']}" for failure in result.get("testFailures", [])]
print("\n".join(lines))
if place := os.environ.get("GITHUB_STEP_SUMMARY"):
    open(place, "a").write("\n".join(lines) + "\n")
