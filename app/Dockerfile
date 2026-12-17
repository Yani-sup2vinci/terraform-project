# Image de base : Node.js 22 sur Alpine Linux (legere)
FROM node:22-alpine

# Dossier de travail dans le conteneur
WORKDIR /app

# 1) Installer les dependances (aws-sdk en plus : absent du package.json)
COPY --chown=node:node package*.json ./
RUN npm install --omit=dev aws-sdk@2

# 2) Copier le code de l'application (+ init-db.js et init.sql, qui creent la table)
COPY --chown=node:node . .

# L'app ecoute sur le port 3000 dans le conteneur
ENV APP_PORT=3000
EXPOSE 3000

# Ne pas tourner en root (securite)
USER node

# Au demarrage : creer la table "students" si besoin (init-db.js), PUIS lancer l'app.
# "exec" : node remplace le shell et recoit directement les signaux d'arret de Docker.
CMD ["sh", "-c", "node init-db.js && exec node index.js"]