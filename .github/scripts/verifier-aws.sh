#!/usr/bin/env bash
# Lance au debut de chaque job du pipeline qui utilise AWS.
#   1. Masque l'identite AWS dans les journaux : le depot est PUBLIC, et les messages
#      d'erreur d'AWS affichent l'ARN complet, qui contient l'e-mail de l'etudiant.
#   2. Verifie que les identifiants du labo (secrets GitHub) sont encore valides.
set -u

# 1) Masquer AVANT tout autre appel AWS.
#    get-caller-identity repond meme quand le labo est arrete : c'est le seul appel jamais bloque.
if ARN=$(aws sts get-caller-identity --query Arn --output text 2>/dev/null); then
  SESSION="${ARN##*/}"                            # ex : user1234=prenom.nom@ecole.fr
  echo "::add-mask::$SESSION"
  echo "::add-mask::${SESSION#*=}"                # l'e-mail seul
  echo "::add-mask::$(echo "$ARN" | cut -d: -f5)" # le numero de compte AWS
fi

# 2) Tester un vrai droit. Quand le labo est arrete (fin de session ou "End Lab"), AWS Academy
#    ajoute la regle "voc-cancel-cred" qui bloque tout, sauf get-caller-identity.
if ! aws ecr describe-repositories --repository-names "$ECR_REPOSITORY" > /dev/null 2>&1; then
  echo "::error::Identifiants AWS invalides ou labo arrete (voc-cancel-cred). Faire Start Lab, mettre a jour les secrets AWS_ACCESS_KEY_ID, AWS_SECRET_ACCESS_KEY et AWS_SESSION_TOKEN, puis relancer le workflow."
  exit 1
fi
echo "Identifiants AWS valides (identite masquee dans les journaux)"
