#!/usr/bin/env bash
# Phase 7 : lance "terraform <arguments>" dans le pipeline Terraform (.github/workflows/terraform.yml).
#
# Le depot est PUBLIC : les journaux GitHub Actions sont visibles par tous. La sortie de Terraform
# passe donc par un filtre qui masque (***) :
#   - les adresses e-mail : une erreur AWS peut afficher l'ARN de la session du labo,
#     qui contient l'e-mail de l'etudiant ;
#   - les numeros de compte AWS (12 chiffres).
#
# La sortie masquee est aussi copiee dans $RUNNER_TEMP/terraform.log, HORS du depot
# (sinon elle serait envoyee a HCP avec le code), pour que les etapes suivantes la lisent.
# Un resume (Plan: ... / Apply complete! ... + lien vers l'execution HCP) est ajoute a la page du job.
#
# Exemple : bash .github/scripts/terraform-masque.sh plan -no-color
set -o pipefail

LOG="${RUNNER_TEMP:-/tmp}/terraform.log"

terraform "$@" 2>&1 \
  | sed -u -E \
      -e 's/[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}/***/g' \
      -e 's/[0-9]{12}/***/g' \
  | tee "$LOG"
STATUS=$? # code de retour de terraform (grace a pipefail)

if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then
  {
    echo "### terraform $1"
    grep -E '^(Plan:|No changes\.|Apply complete!|(│ )?Error:)' "$LOG" | sed 's/^/- /'
    grep -oE 'https://app\.terraform\.io/app/[^ ]+/runs/run-[A-Za-z0-9]+' "$LOG" | head -1 \
      | sed 's/^/- Execution dans HCP Terraform : /'
  } >> "$GITHUB_STEP_SUMMARY"
fi

exit $STATUS
