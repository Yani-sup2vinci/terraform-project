# Application web « Dossiers étudiants » sur AWS avec Terraform

Preuve de concept (POC) pour l'Université Exemple : héberger l'application web des dossiers étudiants sur AWS, de façon **hautement disponible, scalable, sécurisée et économique**, en suivant les bonnes pratiques du AWS Well-Architected Framework.

Toute l'infrastructure est décrite en **Terraform** et déployée dans un labo **AWS Academy** (région `us-east-1`).

---

## Les phases du projet

| Phase | Objectif | Fichiers principaux |
|---|---|---|
| **1** | Application web de base : app Node.js + MySQL sur **une seule** EC2 | `main.tf`, `UserdataScript-phase-2.sh` |
| **2** | **Découplage** : base de données sur **Amazon RDS**, identifiants dans **Secrets Manager**, app sur une nouvelle EC2 | `network.tf`, `security.tf`, `rds.tf`, `secrets.tf`, `app.tf`, `UserdataScript-phase-3.sh` |
| 3 | Haute disponibilité : Load Balancer + Auto Scaling | branche `phase-3` |
| **4** | **Packaging** : image Docker, stockée dans **Amazon ECR**, testée en local puis sur une EC2 | `app/` (dont `app/Dockerfile`), `ecr.tf`, `docker-server.tf`, `UserdataScript-docker.sh` |
| 5 | Pipeline CI/CD | *à venir* |
| 6 | Orchestrateur (ECS / EKS) | *à venir* |
| 7 | Améliorations (monitoring, authentification…) | *à venir* |

> Les scripts AWS sont numérotés autrement que nos phases : `UserdataScript-phase-2.sh` correspond à **notre phase 1**, `UserdataScript-phase-3.sh` à **notre phase 2**.

---

## Architecture (phases 2 et 4)

```
                     Internet
                        │
               [Internet Gateway]
                        │
VPC 10.0.0.0/16 ────────┼──────────────────────────────────────────
                        │
  Subnet PUBLIC 10.0.1.0/24 (us-east-1a)
     ├─ EC2 « university-poc-web-server »  (phase 1 : app + MySQL)
     │       └─ source de la migration des données
     ├─ EC2 « university-app-server »      (phase 2 : app installée par script)
     └─ EC2 « university-docker-server »   (phase 4 : app en conteneur Docker)
             │  0) télécharge l'image  ◄── Amazon ECR « university-students-app »
             │  1) lit le secret « Mydbsecret » ──► AWS Secrets Manager
             │  2) se connecte à MySQL (port 3306)
             ▼
  Subnet PRIVÉ 10.0.2.0/24 (us-east-1a) ── RDS MySQL 8.0 « university-students-db »
  Subnet PRIVÉ 10.0.3.0/24 (us-east-1b) ── (exigé par le DB subnet group : 2 AZ)
```

### Flux au démarrage du serveur d'application
1. L'EC2 démarre et son script de démarrage installe l'application : directement en phase 2, sous forme de conteneur Docker en phase 4. Il n'y a **ni MySQL ni mot de passe** sur la machine.
2. L'application demande le secret `Mydbsecret` à Secrets Manager. L'EC2 y a droit grâce au rôle IAM `LabInstanceProfile`.
3. Le secret renvoie `{ "user", "password", "host", "db" }`.
4. À chaque requête, l'application se connecte à RDS. Le pare-feu de RDS n'accepte que les serveurs d'application.

---

## Contenu du dépôt

| Fichier | Rôle |
|---|---|
| `terraform.tf` | Version de Terraform, providers (`aws`, `random`) et backend HCP Terraform |
| `variables.tf` | Paramètres modifiables (région, CIDR, type d'instance, taille RDS, tag de l'image…) |
| `outputs.tf` | Valeurs affichées après le déploiement (URL, adresse RDS, URL ECR…) |
| `main.tf` | **Phase 1** : VPC, Internet Gateway, subnet public, SG web, EC2 app + MySQL |
| `UserdataScript-phase-2.sh` | Script de démarrage de l'EC2 de la phase 1 |
| `network.tf` | **Phase 2** : 2 subnets privés, table de routage privée (sans Internet), DB subnet group |
| `security.tf` | **Phase 2** : SG du serveur d'application et SG de la base |
| `rds.tf` | **Phase 2** : mot de passe aléatoire + instance RDS MySQL |
| `secrets.tf` | **Phase 2** : secret `Mydbsecret` (identifiants de la base) |
| `app.tf` | **Phase 2** : EC2 du serveur d'application |
| `UserdataScript-phase-3.sh` | Script de démarrage de l'EC2 de la phase 2 (sans MySQL) |
| `app/` | **Phase 4** : code source de l'application (fourni par AWS, **non modifié**) |
| `app/Dockerfile` | **Phase 4** : recette de l'image Docker |
| `app/.dockerignore` | **Phase 4** : fichiers exclus de l'image |
| `app/docker-compose.yml`, `app/init.sql` | **Phase 4** : test local (app + MySQL) |
| `ecr.tf` | **Phase 4** : dépôt d'images Amazon ECR |
| `docker-server.tf` | **Phase 4** : EC2 qui lance l'image depuis ECR |
| `UserdataScript-docker.sh` | **Phase 4** : script de démarrage de l'EC2 Docker |
| `.terraformignore` | Fichiers **non envoyés** à HCP Terraform (`.env`, state, `node_modules`…) |

---

## Prérequis

- Terraform ≥ 1.2 et AWS CLI v2 installés
- **Docker Desktop** lancé, avec `docker buildx` et `docker compose` (phase 4)
- Un labo AWS Academy **démarré** (rond vert)
- Un compte HCP Terraform membre de l'organisation `devops-casa`

---

## Déploiement

### 1. Identifiants AWS (à refaire à chaque « Start Lab »)

Dans AWS Academy, ouvre **AWS Details → AWS CLI : Show** et copie le bloc dans un fichier `.env` à la racine du projet. Ce fichier n'est **jamais** commité.

```
[default]
aws_access_key_id=...
aws_secret_access_key=...
aws_session_token=...
```

Copie-le ensuite pour la CLI AWS :

```bash
cp .env ~/.aws/credentials
aws configure set region us-east-1
aws sts get-caller-identity          # doit afficher le compte du labo
```

### 2. HCP Terraform

Le state est stocké dans HCP Terraform (organisation `devops-casa`, projet « Projet Terraform », workspace **`iac-project`**). Le plan et l'apply sont exécutés à distance (mode **Remote**).

> **Règle d'équipe : un workspace = un seul labo AWS.** `iac-project` contient le state du labo qui héberge l'infrastructure du projet. Ne jamais y mettre les identifiants d'un autre labo : Terraform mélangerait les ressources des deux comptes. Pour faire des essais dans un autre labo, il faut créer un autre workspace.

1. `terraform login`
2. Dans l'interface HCP, ouvre le workspace puis **Variables** et ajoute 3 variables de catégorie **Environment variable**, cochées **Sensitive** :

   | Key | Valeur (depuis `.env`) |
   |---|---|
   | `AWS_ACCESS_KEY_ID` | `aws_access_key_id` |
   | `AWS_SECRET_ACCESS_KEY` | `aws_secret_access_key` |
   | `AWS_SESSION_TOKEN` | `aws_session_token` |

   ⚠️ Ces valeurs changent à **chaque** démarrage du labo : il faut les mettre à jour, sinon l'erreur `voc-cancel-cred` apparaît.

### 3. Lancer Terraform

```bash
terraform init
terraform validate
terraform plan
terraform apply       # environ 10 minutes au premier déploiement (RDS est long à créer)
terraform output
```

Pour la phase 4, l'image doit être **poussée dans ECR** avant que l'EC2 Docker puisse la lancer (voir plus bas). Le script de démarrage réessaie automatiquement tant que l'image n'est pas disponible.

Après un « End Lab » puis un « Start Lab », les IP publiques des EC2 changent. Pour les mettre à jour :

```bash
terraform apply -refresh-only
```

---

## Phase 2 : migration des données vers RDS (Script-3)

L'application ne crée pas la table `students` : elle est créée dans RDS par la migration. Ce prérequis vaut aussi pour la phase 4.

1. Sur le site de la phase 1 (`web_url`), ajoute quelques étudiants.
2. Récupère le mot de passe RDS (c'est la valeur de `"password"`) :
   ```bash
   aws secretsmanager get-secret-value --secret-id Mydbsecret --query SecretString --output text
   ```
3. Connecte-toi à l'EC2 de la **phase 1** : console EC2, instance `university-poc-web-server`, **Connect → EC2 Instance Connect**. L'invite doit afficher l'IP privée `phase1_private_ip`. Si tu es sur l'EC2 app, `mysql` répond `Can't connect to local MySQL server`.
4. Lance l'export puis l'import (rien ne s'affiche quand tu colles le mot de passe) :
   ```bash
   sudo mysqldump -u root --databases STUDENTS --set-gtid-purged=OFF > data.sql
   mysql -h <rds_address> -u nodeapp -p STUDENTS < data.sql
   mysql -h <rds_address> -u nodeapp -p -e "SELECT * FROM STUDENTS.students;"
   ```
5. Pendant la migration, `security.tf` contenait une règle **temporaire** : MySQL ouvert depuis le SG de l'EC2 de la phase 1. Elle a été **supprimée** après la migration, et la base n'accepte plus que le SG des serveurs d'application. Pour refaire une migration, il faut la remettre temporairement.

> **Cloud9** : le sujet propose AWS Cloud9 pour lancer ces commandes. Ce service n'est plus ouvert aux nouveaux comptes depuis 2024. À défaut, on utilise CloudShell, la CLI locale et EC2 Instance Connect.

---

## Phase 4 : packaging Docker et Amazon ECR

Objectif : rendre l'application **facilement déployable** sous forme d'image Docker, stockée dans **Amazon ECR**, et testée **en local** puis **sur une EC2**.

### Étape 1 : lancer Docker Desktop

```bash
docker info          # ne doit pas afficher « Cannot connect to the Docker daemon »
```

### Étape 2 : mettre le code de l'application dans le dépôt

Jusqu'à la phase 2, le code était téléchargé sur l'EC2 au démarrage. Pour construire une image, il doit être dans le dépôt. Il est copié **sans modification** dans `app/` :

```bash
curl -sL -o /tmp/code.zip https://aws-tc-largeobjects.s3.us-west-2.amazonaws.com/CUR-TF-200-ACCAP1-1-91571/1-lab-capstone-project-1/code.zip
unzip -q /tmp/code.zip -x "resources/codebase_partner/node_modules/*" -d /tmp/code
mkdir -p app && cp -R /tmp/code/resources/codebase_partner/. app/
rm -rf /tmp/code /tmp/code.zip
```

`app/node_modules/` est ajouté à `.gitignore` et à `.terraformignore`.

### Étape 3 : le Dockerfile (`app/Dockerfile`)

| Instruction | Pourquoi |
|---|---|
| `FROM node:22-alpine` | Image Node.js LTS légère |
| `COPY --chown=node:node package*.json ./` | Copie les dépendances, qui appartiendront à l'utilisateur `node` |
| `RUN npm install --omit=dev aws-sdk@2` | Installe les dépendances. `aws-sdk` est **absent du `package.json`** alors que l'app l'utilise pour lire le secret. |
| `COPY --chown=node:node . .` | Copie le code. `--chown` est **obligatoire** : les fichiers du zip AWS sont en `rw-------`, l'utilisateur `node` ne pourrait pas les lire (`EACCES`). |
| `ENV APP_PORT=3000` / `EXPOSE 3000` | L'app écoute sur 3000 dans le conteneur, un port non privilégié |
| `USER node` | Le conteneur ne tourne **pas en root** |
| `CMD ["node", "index.js"]` | Commande de démarrage |

`app/.dockerignore` exclut `node_modules`, le Dockerfile, `docker-compose.yml` et `init.sql` de l'image.

### Étape 4 : tester l'image en local (`app/docker-compose.yml` + `app/init.sql`)

**Le problème** : en local, l'app ne peut pas lire le secret AWS. Elle se rabat alors sur MySQL à **`localhost`** (`nodeapp` / `student12` / `STUDENTS`), avec des valeurs codées dans `app/app/config/config.js`.

**La solution** : `docker compose` lance un conteneur **MySQL 8.0** et le conteneur de l'app, avec `network_mode: "service:db"`. Les deux partagent le même réseau, donc `localhost` désigne MySQL pour l'app. `init.sql` crée la table `students` au premier démarrage. Le code de l'app n'est pas modifié.

```bash
cd app
docker compose up --build
# attendre « Server is running on port 3000 »
# en local, « Secrets not found. Proceeding with default values.. » est NORMAL
```

Ouvrir **http://localhost:8080** et tester : afficher, ajouter, modifier et supprimer un étudiant. Pour arrêter :

```bash
docker compose down -v
```

> Les mots de passe de `docker-compose.yml` sont les valeurs de test déjà présentes dans le code de l'app. Ils ne servent **qu'en local**.

### Étape 5 : créer le dépôt ECR (`ecr.tf`)

Dépôt `university-students-app`, avec analyse de vulnérabilités à chaque push (`scan_on_push = true`) et `force_delete = true` pour que `terraform destroy` fonctionne même s'il contient des images.

```bash
terraform plan        # 1 to add
terraform apply
terraform output ecr_repository_url
```

### Étape 6 : construire l'image et la pousser dans ECR

```bash
REPO=<ecr_repository_url>
aws ecr get-login-password --region us-east-1 | docker login --username AWS --password-stdin "${REPO%%/*}"
docker buildx build --platform linux/amd64 -t "${REPO}:latest" -t "${REPO}:v1" --push app/
aws ecr list-images --repository-name university-students-app --output table   # tags latest et v1
```

- **`--platform linux/amd64`** : un Mac Apple Silicon construit par défaut des images **ARM**, alors que les EC2 `t2.micro` sont en **x86**. Sans cette option, le conteneur ne démarre pas sur l'EC2 (`exec format error`).
- **`${REPO}` avec accolades** : dans **zsh**, `$REPO:latest` est mal lu (`:l` veut dire « minuscules »), et l'image part vers un dépôt inexistant `…appatest`.
- Les lignes **sans tag** dans `list-images` sont normales : ce sont la version amd64 et l'attestation ajoutées par `buildx`.

### Étape 7 : lancer l'image sur une EC2 (`docker-server.tf` + `UserdataScript-docker.sh`)

L'EC2 `university-docker-server` :
- réutilise **`app_sg`**, que le SG de la base autorise déjà sur le port 3306 : le conteneur peut joindre RDS sans nouvelle règle ;
- utilise **`LabInstanceProfile`** : `LabRole` contient `AmazonEC2ContainerRegistryReadOnly`, pour télécharger l'image, et peut lire le secret ;
- a `metadata_options` en **IMDSv2 obligatoire** avec **`http_put_response_hop_limit = 2`**. Un conteneur est à un « saut » réseau de plus que l'EC2, et sans ce réglage il ne peut pas obtenir les identifiants du rôle IAM pour lire le secret ;
- reçoit son script de démarrage par `templatefile()` : Terraform y injecte la région, le registre et l'URL de l'image (`image_tag`, `latest` par défaut).

Le script de démarrage installe `docker.io` et `awscli`, se connecte à ECR et télécharge l'image. À chaque étape, il **réessaie** au lieu d'abandonner, car le miroir Ubuntu ou ECR peuvent être momentanément indisponibles. Puis il lance :

```bash
docker run -d --name students-app --restart always -p 80:3000 <image>
```

Le port 80 de l'EC2 est redirigé vers le port 3000 du conteneur. `--restart always` relance le conteneur après un redémarrage de l'EC2, par exemple après un « Start Lab ».

```bash
terraform plan        # 1 to add
terraform apply
terraform output docker_url
```

Compter **3 à 5 minutes** après l'`apply` : l'EC2 installe Docker et télécharge l'image.

### Étape 8 : vérifier sur l'EC2

Se connecter à `university-docker-server` (**Connect → EC2 Instance Connect** ou **Session Manager**), puis :

```bash
sudo docker ps                      # conteneur students-app « Up »
sudo docker logs students-app       # « Server is running on port 3000 », PAS de « Secrets not found »
sudo docker inspect -f '{{.RestartCount}}' students-app   # 0 : le conteneur ne redémarre pas en boucle
sudo tail -n 30 /var/log/cloud-init-output.log   # si le conteneur n'existe pas encore
```

Puis ouvrir `docker_url` et tester : afficher, ajouter, modifier et supprimer. Les données sont celles de **RDS**, migrées en phase 2.

#### Lire les journaux depuis le Mac, sans se connecter (Session Manager)

`LabRole` contient `AmazonSSMManagedInstanceCore` : on peut lancer une commande sur l'EC2 depuis la CLI, sans SSH.

```bash
ID=$(aws ec2 describe-instances \
  --filters "Name=tag:Name,Values=university-docker-server" "Name=instance-state-name,Values=running" \
  --query 'Reservations[].Instances[].InstanceId' --output text)

CID=$(aws ssm send-command --instance-ids "$ID" --document-name AWS-RunShellScript \
  --parameters 'commands=["docker ps","docker logs students-app 2>&1 | tail -20","tail -n 30 /var/log/cloud-init-output.log"]' \
  --query Command.CommandId --output text)

sleep 5
aws ssm get-command-invocation --command-id "$CID" --instance-id "$ID" \
  --query StandardOutputContent --output text
```

C'est ainsi qu'on a trouvé le problème du miroir Ubuntu (voir le tableau de dépannage).

### Déployer une nouvelle version de l'image

```bash
docker buildx build --platform linux/amd64 -t "${REPO}:v2" -t "${REPO}:latest" --push app/
terraform apply -var image_tag=v2   # le script de démarrage change, donc l'EC2 est recréée avec la v2
```

### Résultat de la phase 4

| Exigence du sujet | Réalisation | Validé par |
|---|---|---|
| Créer un Dockerfile | `app/Dockerfile` (Node 22 alpine, utilisateur non-root) | Build OK |
| Stocker l'image sur ECR | Dépôt `university-students-app`, tags `latest` et `v1` | `aws ecr list-images` |
| Tester en local | `docker compose` (app + MySQL 8.0) | CRUD sur http://localhost:8080 |
| Tester sur une EC2 | `university-docker-server` lance l'image depuis ECR | `docker ps` « Up », `RestartCount` = 0, CRUD sur `docker_url` avec les données RDS |

---

## Vérifications (démonstration)

| Test | Commande / action | Résultat attendu |
|---|---|---|
| Le secret existe | `aws secretsmanager get-secret-value --secret-id Mydbsecret --query SecretString --output text` | JSON avec `user`, `password`, `host`, `db` |
| RDS n'est pas public | `aws rds describe-db-instances --query 'DBInstances[].PubliclyAccessible'` | `false` |
| RDS injoignable depuis Internet | `nc -zv -G 5 $(terraform output -raw rds_address) 3306` | **échec** (timeout) |
| L'app lit bien le secret | sur l'EC2 app : `sudo grep -i "secrets not found" /var/log/cloud-init-output.log` | aucune ligne |
| Phase 2 fonctionnelle | navigateur sur `app_url` | afficher, ajouter, modifier, supprimer un étudiant |
| Image testée en local | `docker compose up --build` dans `app/`, puis http://localhost:8080 | CRUD OK |
| Image dans ECR | `aws ecr list-images --repository-name university-students-app` | tags `latest` et `v1` |
| Conteneur sur EC2 | sur l'EC2 Docker : `sudo docker ps` et `sudo docker logs students-app` | `Up`, `Server is running on port 3000` |
| Phase 4 fonctionnelle | navigateur sur `docker_url` | mêmes données que `app_url` (RDS), CRUD OK |

---

## Choix techniques

| Exigence | Réponse |
|---|---|
| Base inaccessible depuis Internet | RDS dans des **subnets privés** sans route vers l'Internet Gateway, avec `publicly_accessible = false` |
| Accès uniquement par les bons ports | SG chaînés : la base accepte le **3306 seulement depuis le SG des serveurs d'application**, qui exposent le **80** |
| Pas d'identifiants en dur | Mot de passe généré par `random_password`, stocké dans **Secrets Manager**, lu via le rôle IAM `LabInstanceProfile` |
| Découplage | L'app et la base sont indépendantes : on pourra ajouter N serveurs web (phase 3) sans toucher à la base |
| Facilement déployable | Image Docker unique, versionnée par tags dans **ECR**, avec un scan de vulnérabilités à chaque push |
| Sécurité du conteneur | Utilisateur **non-root**, image **alpine** légère, IMDSv2 obligatoire |
| Coûts | `t2.micro`, `db.t3.micro` mono-AZ, **pas de NAT Gateway**, pas de sauvegardes automatiques (POC) |

### Points d'attention dans le code
- Le nom du secret (`Mydbsecret`) et la région (`us-east-1`) sont **codés en dur dans l'application** : il ne faut pas les changer.
- Le champ `host` du secret utilise `aws_db_instance.students.address` (l'hôte seul), **pas** `.endpoint`, qui ajoute `:3306` et casserait la connexion.
- L'application lit le secret **une seule fois au démarrage**. C'est pourquoi les EC2 ont un `depends_on` sur la version du secret. Si on modifie le secret, il faut redémarrer l'EC2 ou le conteneur.
- `recovery_window_in_days = 0` : sinon le nom `Mydbsecret` reste bloqué plusieurs jours après un `destroy`.
- Si l'application ne peut pas lire le secret, elle se rabat **sans erreur visible** sur `localhost`, et les variables `APP_DB_*` sont écrasées par ce repli.

---

## Estimation des coûts (us-east-1, à la demande, approximatif)

| Ressource | Coût mensuel estimé |
|---|---|
| 3 × EC2 `t2.micro` (phase 1, phase 2, Docker) | ~25 $ |
| RDS `db.t3.micro` + 20 Go gp2 | ~15 $ |
| 3 IPv4 publiques | ~11 $ |
| Secrets Manager (1 secret) | ~0,40 $ |
| ECR (une image d'environ 100 Mo) | < 0,10 $ |
| **Total** | **~52 $ / mois** |

Une fois la migration faite, l'EC2 de la phase 1 peut être supprimée (−8 $ et −1 IPv4).

---

## Dépannage

| Symptôme | Cause / solution |
|---|---|
| `voc-cancel-cred`, `ExpiredToken` | Le labo a été redémarré : mettre à jour `.env`, `~/.aws/credentials` **et** les variables HCP |
| `Can't connect to local MySQL server` | Tu es sur l'EC2 app (pas de MySQL) : connecte-toi à `university-poc-web-server` |
| La page « Students » affiche « There was an error » | Dans l'ordre : migration pas faite (table absente), puis secret non lu (`Secrets not found` dans le log), puis règle de SG |
| `InvalidParameterValue` sur un security group | Pas d'accents ni d'apostrophes dans les `description` |
| `secret ... scheduled for deletion` | `aws secretsmanager delete-secret --secret-id Mydbsecret --force-delete-without-recovery` |
| Aucune instance visible dans la console | Vérifier la région en haut à droite : **N. Virginia (us-east-1)** |
| `Cannot connect to the Docker daemon` | Docker Desktop n'est pas lancé |
| Conteneur arrêté avec `EACCES: permission denied, open '/app/index.js'` | Il manque `--chown=node:node` sur les `COPY` du Dockerfile |
| `repository with name '…appatest' does not exist` | zsh a mal lu `$REPO:latest` : écrire `"${REPO}:latest"` |
| `exec format error` sur l'EC2 | Image construite pour ARM : reconstruire avec `--platform linux/amd64` |
| `docker_url` ne répond pas juste après l'`apply` | Attendre 3 à 5 minutes, puis lire `/var/log/cloud-init-output.log` sur l'EC2 |
| Journal : `File has unexpected size … Mirror sync in progress?` puis `docker: not found` | Le miroir Ubuntu était en cours de synchronisation et `apt-get update` a échoué. Le script de démarrage réessaie maintenant automatiquement ; sur une ancienne instance, la recréer avec `terraform apply` |
| En local : `Secrets not found. Proceeding with default values..` | **Normal** en local : l'app utilise le MySQL de `docker-compose` |

---

## Nettoyage

```bash
terraform destroy     # supprime aussi le dépôt ECR et ses images (force_delete)
```

---

## Travail en équipe (git)

Chaque phase est développée sur sa propre branche, puis fusionnée dans `main` par une pull request.

| Branche | Contenu |
|---|---|
| `main` | Phases fusionnées (1 et 2) |
| `phase-2` | Découplage RDS + Secrets Manager (fusionnée par la PR #1) |
| `phase-3` | Haute disponibilité : ALB + Auto Scaling |
| `phase-4` | Packaging Docker + ECR |

Pour commencer une nouvelle phase à partir de la dernière version de `main` :

```bash
git checkout main
git pull origin main
git checkout -b phase-N
```

Pour enregistrer et proposer le travail d'une phase :

```bash
git add -A
git status          # vérifier : ni .env, ni *.tfstate, ni app/node_modules
git commit -m "Phase N : ..."
git push -u origin phase-N
```

Ensuite, sur GitHub : **Compare & pull request** vers `main`.

> **Attention aux conflits** : les branches `phase-3` et `phase-4` modifient toutes les deux `outputs.tf` et `variables.tf`, et renomment `network.tf` et `security.tf`. La deuxième branche fusionnée devra résoudre les conflits, en gardant les ajouts des deux branches.
>
> **Un seul labo par workspace** : avant de lancer `terraform apply`, vérifier que les variables AWS du workspace HCP sont bien celles du labo qui contient l'infrastructure.

---

## Sécurité du dépôt

- **Ne jamais committer** `.env`, `*.tfstate` ou `*.pem` (déjà listés dans `.gitignore`).
- Le state contient le mot de passe de la base. Il est stocké chiffré dans HCP Terraform.
- `.terraformignore` empêche l'envoi de `.env`, du state local et de `app/node_modules/` vers HCP Terraform lors des runs distants.

## Limites connues et pistes d'amélioration

- RDS mono-AZ sans sauvegarde : en production, il faudrait `multi_az = true`, `backup_retention_period ≥ 7` et `deletion_protection = true`.
- SSH ouvert à `0.0.0.0/0` : à restreindre via la variable `admin_cidr`, ou à remplacer par SSM Session Manager.
- HTTP uniquement (pas de HTTPS ni d'authentification), comme le permet le sujet.
- Le tag `latest` est modifiable. En production, il faudrait des tags immuables (`image_tag_mutability = "IMMUTABLE"`) et versionnés, par exemple avec le SHA du commit en phase 5.
- L'application utilise **AWS SDK for JavaScript v2**, dont le support est terminé. Passer à la v3 demanderait de modifier le code de l'app, ce que le sujet interdit.
- Phase 3 : l'Application Load Balancer nécessite un **deuxième subnet public** dans une autre AZ.
