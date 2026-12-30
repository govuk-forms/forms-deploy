#!/usr/bin/env bash
set -euo pipefail

echo "=== Drift Detection for ${DEPLOYMENT_NAME} ==="
echo "Timestamp: $(date -Iseconds)"
echo ""

echo "Cloning repository: ${GIT_REPOSITORY_URL}"
git clone --depth 1 --single-branch --branch "${GIT_BRANCH}" "${GIT_REPOSITORY_URL}" /tmp/repo
cd /tmp/repo || exit

echo "Current HEAD: $(git rev-parse HEAD)"
echo ""

# The build log is readable by anyone with CodeBuild access. A plan holds
# attribute values, including secrets, so it is never printed: only resource
# addresses and actions are.

function install_terraform() {
    local version
    version="$(tr -d '[:space:]' <.terraform-version)"

    if command -v terraform >/dev/null 2>&1 && [ "$(terraform version -json | jq -r .terraform_version)" = "${version}" ]; then
        echo "Terraform ${version} already installed"
        return
    fi

    echo "Installing Terraform ${version}"
    local base="https://releases.hashicorp.com/terraform/${version}"
    local zip="terraform_${version}_linux_amd64.zip"
    local workdir
    workdir="$(mktemp -d)"

    curl --fail --location --silent --show-error "${base}/${zip}" -o "${workdir}/${zip}"
    curl --fail --location --silent --show-error "${base}/terraform_${version}_SHA256SUMS" -o "${workdir}/SHA256SUMS"
    (cd "${workdir}" && grep " ${zip}\$" SHA256SUMS | sha256sum -c -)
    unzip -q -o "${workdir}/${zip}" -d /usr/local/bin terraform
    rm -rf "${workdir}"
    terraform version
}

# Lists "<actions> <address>" for every resource the plan would touch. Data
# source reads and plain no-ops are not changes, but a pending import or move
# is a no-op that still needs an apply.
function summarise_plan() {
    local plan_file="$1"
    terraform -chdir="$2" show -json "${plan_file}" | jq -r '
        .resource_changes // []
        | map(select(
            (.change.actions != ["no-op"] and .change.actions != ["read"])
            or .change.importing != null
            or .previous_address != null))
        | map(
            (.change.actions | join("/")) as $actions
            | (if $actions != "no-op" then $actions
               elif .change.importing != null then "import"
               else "move" end) + " " + .address)
        | sort
        | .[]'
}

install_terraform
echo ""

# Roots are the directories with a site.tf. This leaves out tfvars/ and the
# helper directories nested inside roots.
ROOTS=()
for site_file in "infra/deployments/${DEPLOYMENT_NAME}"/*/site.tf; do
    [ -e "${site_file}" ] || continue
    ROOTS+=("$(basename "$(dirname "${site_file}")")")
done

if [ ${#ROOTS[@]} -eq 0 ]; then
    echo "ERROR: No Terraform roots found for deployment: ${DEPLOYMENT_NAME}"
    exit 1
fi

MAX_RESOURCES_LISTED=10
TOTAL_ROOTS=${#ROOTS[@]}
CLEAN_COUNT=0
DRIFT_DETECTED_COUNT=0
ERROR_COUNT=0
DRIFTED_ROOTS_LIST=""
FIRST_DRIFTED_ROOT=""

WORK_DIR="$(mktemp -d)"

for ROOT in "${ROOTS[@]}"; do
    ROOT_PATH="${DEPLOYMENT_NAME}/${ROOT}"
    ROOT_DIR="infra/deployments/${ROOT_PATH}"
    PLAN_FILE="${WORK_DIR}/${ROOT}.tfplan"
    PLAN_LOG="${WORK_DIR}/${ROOT}.log"

    echo "--- Checking: ${ROOT_PATH} ---"

    rc=0
    DRIFT_PLAN_FILE="${PLAN_FILE}" TF_IN_AUTOMATION=1 TF_CLI_ARGS="-no-color" \
        ./support/invoke-terraform.sh -a drift-plan -d "${DEPLOYMENT_NAME}" -e "${DEPLOYMENT_NAME}" -r "${ROOT}" \
        >"${PLAN_LOG}" 2>&1 || rc=$?

    case "${rc}" in
    0)
        echo "  ✅ NO DRIFT: Infrastructure matches the code"
        CLEAN_COUNT=$((CLEAN_COUNT + 1))
        ;;
    2)
        # The root has drifted whether or not the summary works, so a failed
        # summary must not stop the notification going out.
        CHANGES="$(summarise_plan "${PLAN_FILE}" "${ROOT_DIR}" 2>>"${PLAN_LOG}")" || CHANGES="could not summarise plan"
        echo "  ⚠️  DRIFT DETECTED: Plan has changes"
        DRIFT_DETECTED_COUNT=$((DRIFT_DETECTED_COUNT + 1))
        if [ -z "${FIRST_DRIFTED_ROOT}" ]; then
            FIRST_DRIFTED_ROOT="${ROOT_PATH}"
        fi

        DRIFTED_ROOTS_LIST="${DRIFTED_ROOTS_LIST}- ${ROOT_PATH}"$'\n'
        if [ -z "${CHANGES}" ]; then
            echo "    (output changes only)"
            DRIFTED_ROOTS_LIST="${DRIFTED_ROOTS_LIST}  - output changes only"$'\n'
        else
            while IFS= read -r line; do
                echo "    - ${line}"
            done <<<"${CHANGES}"

            while IFS= read -r line; do
                DRIFTED_ROOTS_LIST="${DRIFTED_ROOTS_LIST}  - ${line}"$'\n'
            done < <(head -n "${MAX_RESOURCES_LISTED}" <<<"${CHANGES}")

            TOTAL_CHANGES="$(wc -l <<<"${CHANGES}")"
            if [ "${TOTAL_CHANGES}" -gt "${MAX_RESOURCES_LISTED}" ]; then
                DRIFTED_ROOTS_LIST="${DRIFTED_ROOTS_LIST}  - and $((TOTAL_CHANGES - MAX_RESOURCES_LISTED)) more"$'\n'
            fi
        fi
        ;;
    *)
        echo "  ❌ ERROR: terraform exited ${rc}"
        # The error heading and the file and line it points at. Diagnostics can
        # quote source and attribute values, so the rest is not printed.
        grep -E '^(Error:|  on .+ line [0-9]+)' "${PLAN_LOG}" | cut -c1-300 | head -n 10 | sed 's/^/    /' || true
        ERROR_COUNT=$((ERROR_COUNT + 1))
        DRIFTED_ROOTS_LIST="${DRIFTED_ROOTS_LIST}- ${ROOT_PATH} (plan failed)"$'\n'
        ;;
    esac

    rm -f "${PLAN_FILE}"
    echo ""
done

DRIFTED_ROOTS_LIST="${DRIFTED_ROOTS_LIST%$'\n'}"

echo "==================================================================="
echo "=== DRIFT DETECTION SUMMARY ==="
echo "==================================================================="
echo "Deployment:        ${DEPLOYMENT_NAME}"
echo "Total roots:       ${TOTAL_ROOTS}"
echo "No drift:          ${CLEAN_COUNT}"
echo "Drift detected:    ${DRIFT_DETECTED_COUNT}"
echo "Plan errors:       ${ERROR_COUNT}"
echo ""

if [ "${DRIFT_DETECTED_COUNT}" -eq 0 ] && [ "${ERROR_COUNT}" -eq 0 ]; then
    echo "✅ No drift in any root"
    exit 0
fi

echo "⚠️  ATTENTION REQUIRED:"
echo "${DRIFTED_ROOTS_LIST}"
echo ""
echo "Sending drift notification to EventBridge..."

# The notification text depends on whether roots drifted, failed to plan, or
# both, so it is built here and the EventBridge template only passes it on.
if [ "${ERROR_COUNT}" -eq 0 ]; then
    TITLE=":warning: Terraform Drift Detected: ${DEPLOYMENT_NAME}"
    SUMMARY="${DRIFT_DETECTED_COUNT} out of ${TOTAL_ROOTS} Terraform roots in the ${DEPLOYMENT_NAME} deployment differ from the code on main:"
    NEXT_STEP="Reapply the affected Terraform roots to bring infrastructure back in line with the IaC definitions: \`make ${DEPLOYMENT_NAME}_apply_all\`"
elif [ "${DRIFT_DETECTED_COUNT}" -eq 0 ]; then
    TITLE=":x: Terraform Drift Check Failed: ${DEPLOYMENT_NAME}"
    SUMMARY="The drift check could not plan ${ERROR_COUNT} out of ${TOTAL_ROOTS} Terraform roots in the ${DEPLOYMENT_NAME} deployment, so it has not checked them for drift:"
    NEXT_STEP="Read the build log for the plan errors. Nothing needs reapplying until the check can plan these roots."
else
    TITLE=":warning: Terraform Drift Detected: ${DEPLOYMENT_NAME}"
    SUMMARY="${DRIFT_DETECTED_COUNT} out of ${TOTAL_ROOTS} Terraform roots in the ${DEPLOYMENT_NAME} deployment differ from the code on main, and ${ERROR_COUNT} could not be planned:"
    NEXT_STEP="Apply the roots that differ one at a time, for example \`make ${DEPLOYMENT_NAME} ${FIRST_DRIFTED_ROOT} apply\`. \`make ${DEPLOYMENT_NAME}_apply_all\` would also run the roots that could not be planned. Read the build log for those."
fi

# The whole description is one event field. EventBridge does not escape values
# inside a quoted template string, and resource addresses contain quotes.
DESCRIPTION="${SUMMARY}"$'\n\n'"${DRIFTED_ROOTS_LIST}"

DETAIL_JSON=$(jq -n \
    --arg deployment "${DEPLOYMENT_NAME}" \
    --arg buildArn "${CODEBUILD_BUILD_ARN}" \
    --arg title "${TITLE}" \
    --arg description "${DESCRIPTION}" \
    --arg nextStep "${NEXT_STEP}" \
    --arg driftedRoots "${DRIFTED_ROOTS_LIST}" \
    --argjson driftCount "${DRIFT_DETECTED_COUNT}" \
    --argjson errorCount "${ERROR_COUNT}" \
    --argjson totalCount "${TOTAL_ROOTS}" \
    '{
        "deployment-name": $deployment,
        "build-arn": $buildArn,
        "drift-status": "FAILED",
        "title": $title,
        "description": $description,
        "next-step": $nextStep,
        "drifted-roots": $driftedRoots,
        "drift-count": $driftCount,
        "error-count": $errorCount,
        "total-roots": $totalCount
    }')

ENTRIES=$(jq -n \
    --arg buildArn "${CODEBUILD_BUILD_ARN}" \
    --arg detail "${DETAIL_JSON}" \
    '[{
        "DetailType": "Terraform Drift Detection Result",
        "Source": "custom",
        "Resources": [$buildArn],
        "Detail": $detail
    }]')

aws events put-events --entries "${ENTRIES}"
echo "Drift notification sent."

exit 2
