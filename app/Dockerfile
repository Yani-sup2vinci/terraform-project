# Image de base : Node.js 22 sur Alpine Linux (legere)
FROM node:22-alpine

# Dossier de travail dans le conteneur
WORKDIR /app

# 1) Installer les dependances (aws-sdk en plus : absent du package.json)
COPY --chown=node:node package*.json ./
RUN npm install --omit=dev aws-sdk@2

# 2) Copier le code de l'application
COPY --chown=node:node . .

# L'app ecoute sur le port 3000 dans le conteneur
ENV APP_PORT=3000
EXPOSE 3000

# Ne pas tourner en root (securite)
USER node

CMD ["node", "index.js"]