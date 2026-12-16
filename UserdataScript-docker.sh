#!/bin/bash -xe
# Phase 4 : lancer l'application depuis l'image Docker stockee dans ECR
# apt-get update peut echouer temporairement (miroir Ubuntu en cours de synchro) :
# on reessaie au lieu d'arreter tout le script
for i in 1 2 3 4 5; do
  apt-get update -y && break
  echo "apt-get update a echoue (essai $i), nouvel essai dans 20 s"
  sleep 20
done

# Installer Docker et la CLI AWS (on reessaie si besoin)
until apt-get install -y docker.io awscli; do
  sleep 20
  apt-get update -y || true
done
systemctl enable --now docker

# Connexion a ECR (on reessaie tant que ca ne marche pas)
until aws ecr get-login-password --region ${region} | docker login --username AWS --password-stdin ${registry}; do
  sleep 15
done

# Telecharger l'image (on reessaie si besoin)
until docker pull ${image_url}; do
  sleep 30
done

# Lancer le conteneur : port 80 de l'EC2 -> port 3000 du conteneur
docker run -d --name students-app --restart always -p 80:3000 ${image_url}
