# Application web « Dossiers étudiants » sur AWS avec Terraform

Preuve de concept (POC) pour l'Université Exemple : héberger l'application web des dossiers étudiants sur AWS, de façon **hautement disponible, scalable, sécurisée et économique**, en suivant les bonnes pratiques du AWS Well-Architected Framework.

Toute l'infrastructure est décrite en **Terraform** et déployée dans un labo **AWS Academy** (région `us-east-1`).

---

## Les phases du projet

| Phase | Objectif | Fichiers principaux |
|---|---|---|
| **1** | Application web de base : app Node.js + MySQL sur **une seule** EC2 | `main.tf` (réseau). L'EC2 de la phase 1 et son script ont été **retirés en phase 3**. |
| **2** | **Découplage** : base de données sur **Amazon RDS**, identifiants dans **Secrets Manager**, app sur une EC2 séparée | `network.tf`, `security.tf` (`db_sg`), `rds.tf`, `secrets.tf`. L'EC2 app est **remplacée par l'Auto Scaling en phase 3**. |
| **3** | **Haute disponibilité** : Application Load Balancer + Auto Scaling Group sur 2 AZ | `main.tf` (2 subnets publics), `alb.tf`, `app.tf` (launch template + ASG), `security.tf` (`alb_sg`, `app_sg`) |
| **4** | **Packaging** : image Docker, stockée dans **Amazon ECR**, testée en local puis sur une EC2 | `app/` (dont `app/Dockerfile`), `ecr.tf`, `docker-server.tf`, `UserdataScript-docker.sh`, `security.tf` (`docker_sg`) |
| **5** | **Pipeline CI/CD** (GitHub Actions) : build + test, push de l'image dans ECR, déploiement sans coupure sur l'ASG, test de charge | `.github/workflows/cicd.yml`, `loadtest/load-test.js`, `app.tf` (l'ASG lance l'image Docker), `ecr.tf` (politique de rétention) |
| **6** | **Orchestrateur** : l'application tourne sur **Amazon ECS (EC2)** | `ecs.tf` (cluster, ASG d'instances ECS, définition de tâche, service). Remplace `app.tf`. Le pipeline (`cicd.yml`) déploie avec ECS. |
| **7** | **Améliorations** : (1) **surveillance** : alarmes CloudWatch, métrique tirée des logs, tableau de bord, alertes SNS ; (2) **CI/CD du code Terraform** (GitHub Actions + HCP Terraform) : format, validation et rapport de sécurité Checkov, plan sur chaque PR, apply automatique sur `main` avec garde-fou contre les suppressions | `monitoring.tf` ; `.github/workflows/terraform.yml`, `.github/scripts/terraform-masque.sh` |

> Les scripts de démarrage fournis par AWS (`UserdataScript-phase-2.sh` pour notre phase 1, `UserdataScript-phase-3.sh` pour notre phase 2) ont été retirés. Depuis la phase 5, **toutes** les instances lancent l'image Docker avec `UserdataScript-docker.sh`.

---

## Architecture (phases 2 à 5, remplacée par ECS en phase 6 : voir « Phase 6 »)

```
  GitHub Actions (phase 5) ── push de l'image ──► Amazon ECR « university-students-app »
          │                                              │ (image « latest » téléchargée
          └── renouvellement de l'ASG + test de charge   │  au démarrage des instances)
                                                         ▼
                              Internet
                                 │
                   ┌─────────────┴──────────────┐
                   │                            │ (accès direct, phase 4)
        ALB « university-app-alb »              │
        HTTP 80 — SG alb_sg                     │
                   │ (port 80, depuis alb_sg uniquement)
VPC 10.0.0.0/16 ───┼────────────────────────────┼──────────────────────────
                   │                            │
  Subnet PUBLIC 10.0.1.0/24 (us-east-1a)        │
     ├─ instance ASG « university-app-asg »     │   (app_sg)
     └─ EC2 « university-docker-server » ◄──────┘   (app_sg + docker_sg)
             │  image ◄── Amazon ECR « university-students-app »
  Subnet PUBLIC 10.0.4.0/24 (us-east-1b)
     └─ instance ASG « university-app-asg »         (app_sg)

  Toutes les instances lisent le secret « Mydbsecret » (Secrets Manager)
  puis se connectent à MySQL sur le port 3306 (autorisé depuis app_sg uniquement)
                   ▼
  Subnet PRIVÉ 10.0.2.0/24 (us-east-1a) ── RDS MySQL 8.0 « university-students-db »
  Subnet PRIVÉ 10.0.3.0/24 (us-east-1b) ── (exigé par le DB subnet group : 2 AZ)
```

- **Phase 3** : l'**Auto Scaling Group** maintient 2 à 4 instances (2 au départ), réparties sur **2 AZ**, derrière l'**ALB**. Si une instance tombe ou échoue au health check, l'ASG la remplace. Si le CPU moyen dépasse 50 %, il en ajoute.
- **Phase 4** : l'EC2 Docker n'est pas derrière l'ALB. On la teste directement sur `docker_url`, grâce au SG `docker_sg`.
- **Phase 5** : les instances de l'ASG lancent elles aussi l'image Docker d'ECR. À chaque modification de l'app, le pipeline GitHub Actions teste l'image, la pousse dans ECR, renouvelle les instances de l'ASG **sans coupure** (il en ajoute de nouvelles, puis retire les anciennes), puis lance un test de charge sur l'ALB.

### Flux au démarrage d'un serveur d'application
1. L'instance démarre et son script (`UserdataScript-docker.sh`) installe Docker, télécharge l'image depuis ECR et lance le conteneur. C'est vrai pour les instances de l'ASG comme pour l'EC2 de la phase 4. Il n'y a **ni MySQL ni mot de passe** sur la machine.
2. L'application demande le secret `Mydbsecret` à Secrets Manager. L'instance y a droit grâce au rôle IAM `LabInstanceProfile`.
3. Le secret renvoie `{ "user", "password", "host", "db" }`.
4. À chaque requête, l'application se connecte à RDS. Le pare-feu de RDS n'accepte que les serveurs d'application (`app_sg`).

---

## Contenu du dépôt

| Fichier | Rôle |
|---|---|
| `terraform.tf` | Version de Terraform, providers (`aws`, `random`) et backend HCP Terraform |
| `variables.tf` | Paramètres modifiables (région, CIDR, type d'instance, taille RDS, tag de l'image…) |
| `outputs.tf` | Valeurs affichées après le déploiement (URL, adresse RDS, URL ECR…) |
| `main.tf` | VPC, Internet Gateway, **2 subnets publics** (2 AZ), table de routage publique, et blocs `moved` (voir « Points d'attention ») |
| `network.tf` | **Phase 2** : 2 subnets privés, table de routage privée (sans Internet), DB subnet group |
| `security.tf` | SG de l'ALB (`alb_sg`), des serveurs d'application (`app_sg`), de la base (`db_sg`) et de l'EC2 Docker (`docker_sg`) |
| `rds.tf` | **Phase 2** : mot de passe aléatoire + instance RDS MySQL |
| `secrets.tf` | **Phase 2** : secret `Mydbsecret` (identifiants de la base) |
| `alb.tf` | **Phase 3** : Application Load Balancer, target group (health check sur `/`), listener HTTP 80 |
| `ecs.tf` | **Phase 6** : cluster ECS, launch template + Auto Scaling Group des instances ECS (2 à 4, 2 AZ, scaling CPU 50 %), définition de tâche, service ECS, journaux CloudWatch. Remplace `app.tf` (ASG Ubuntu des phases 3 à 5). |
| `app/` | **Phase 4** : code source de l'application (fourni par AWS, **non modifié**) |
| `app/Dockerfile` | **Phase 4** : recette de l'image Docker. Au démarrage, le conteneur lance `init-db.js` puis l'app |
| `app/init-db.js` | Crée la table `students` si elle n'existe pas (base RDS neuve), avant de démarrer l'app. Ajouté par nous : le code de l'app n'est pas modifié |
| `app/.dockerignore` | **Phase 4** : fichiers exclus de l'image |
| `app/docker-compose.yml` | **Phase 4** : test local (app + MySQL vide). **Phase 5** : test d'intégration du pipeline |
| `app/init.sql` | Structure de la table `students`, lue par `init-db.js` |
| `ecr.tf` | **Phase 4** : dépôt d'images Amazon ECR. **Phase 5** : on ne garde que les 10 dernières images |
| `docker-server.tf` | **Phase 4** : EC2 qui lance l'image depuis ECR |
| `UserdataScript-docker.sh` | Script de démarrage : installe Docker et lance l'image ECR (EC2 Docker **et** instances de l'ASG) |
| `.github/workflows/cicd.yml` | **Phase 5** : pipeline CI/CD GitHub Actions (4 jobs) |
| `loadtest/load-test.js` | **Phase 5** : scénario du test de charge (k6) |
| `.github/workflows/terraform.yml` | **Phase 7** : pipeline CI/CD du code Terraform (qualité, plan sur les PR, apply sur `main`) |
| `.github/scripts/terraform-masque.sh` | **Phase 7** : lance `terraform` en masquant l'e-mail et le numéro de compte AWS dans les journaux publics |
| `.terraformignore` | Fichiers **non envoyés** à HCP Terraform (`.env`, state, `node_modules`…) |

---

## Prérequis

- Terraform ≥ 1.2 et AWS CLI v2 installés
- **Docker Desktop** lancé, avec `docker buildx` et `docker compose` (phase 4)
- Un labo AWS Academy **démarré** (rond vert)
- Un compte HCP Terraform membre de l'organisation `devops-casa`
- Un compte GitHub **Owner** de l'organisation GitHub `devops-casa` (phase 5 : pour gérer les secrets du pipeline)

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

> **Récapitulatif : à chaque « Start Lab », les identifiants sont à mettre à jour à 4 endroits**
> 1. le fichier `.env` ;
> 2. `~/.aws/credentials` (`cp .env ~/.aws/credentials`) ;
> 3. les 3 variables du workspace HCP `iac-project` ;
> 4. les 3 secrets GitHub du pipeline (phase 5) : **Settings → Secrets and variables → Actions**.
>
> Le jeton HCP du pipeline Terraform (secret `TF_API_TOKEN`, phase 7) ne dépend pas du labo : il n'est à refaire qu'à sa date d'expiration.

### 3. Lancer Terraform

```bash
terraform init
terraform validate
terraform plan
terraform apply       # environ 10 minutes au premier déploiement (RDS est long à créer)
terraform output
```

**Toujours lire le `terraform plan` avant l'`apply`.** Aucun remplacement (`-/+`) ne doit toucher RDS, le secret, les subnets ou les security groups : ce serait une perte de données ou un blocage.

Après l'`apply`, l'application est accessible via l'**ALB** (`app_url`, environ 5 minutes après la création de l'ASG, le temps des health checks). L'EC2 Docker est accessible sur `docker_url`.

Depuis la phase 4, l'image doit être **poussée dans ECR** avant que les instances puissent la lancer (voir plus bas). Le script de démarrage réessaie automatiquement tant que l'image n'est pas disponible. Depuis la phase 5, c'est le pipeline qui pousse l'image.

Après un « End Lab » puis un « Start Lab », les IP publiques des EC2 changent. Pour les mettre à jour :

```bash
terraform apply -refresh-only
```

---

## Phase 2 : migration des données vers RDS (Script-3)

L'application ne crée pas la table `students`. En phase 2, elle a été créée dans RDS par cette migration. **Depuis, l'image Docker la crée automatiquement** si elle n'existe pas (voir « Créer la table sur un labo neuf » ci-dessous).

> **Historique** : cette migration a été faite pendant la phase 2, depuis l'EC2 de la phase 1. Cette EC2 (et les outputs `web_url` et `phase1_private_ip`) **n'existe plus depuis la phase 3**. Les données migrées restent dans RDS tant qu'on ne fait pas `terraform destroy`.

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

### Se connecter à la base RDS

RDS est privée : on ne peut s'y connecter que depuis une instance qui porte `app_sg`. Depuis l'EC2 Docker (**Connect → EC2 Instance Connect**), on lance le client `mysql` dans un conteneur :

```bash
sudo docker run -it --rm mysql:8.0 mysql -h <rds_address> -u nodeapp -p STUDENTS
```

Le mot de passe se trouve dans le secret :

```bash
aws secretsmanager get-secret-value --secret-id Mydbsecret --query SecretString --output text
```

### Créer la table sur un labo neuf

**C'est automatique.** Sur un labo neuf, ou après un `terraform destroy` puis `apply`, la base RDS est vide. Au démarrage, chaque conteneur de l'app lance d'abord `app/init-db.js` (voir le `CMD` du Dockerfile). Ce script :
1. lit les paramètres de connexion dans le secret `Mydbsecret`, comme l'app ;
2. exécute `app/init.sql` : `CREATE TABLE IF NOT EXISTS students …`. Si la table existe déjà, rien ne change et **les données ne sont jamais effacées** ;
3. réessaie toutes les 5 s pendant 2 min 30 si la base ne répond pas encore ;
4. démarre l'app seulement ensuite.

Pour le vérifier sur une instance : `sudo docker logs students-app 2>&1 | grep init-db` doit afficher `[init-db] table students prete`.

Méthode manuelle (secours), dans la session `mysql` ci-dessus :

```sql
CREATE TABLE IF NOT EXISTS students (
  id INT NOT NULL AUTO_INCREMENT,
  name VARCHAR(255) NOT NULL,
  address VARCHAR(255) NOT NULL,
  city VARCHAR(255) NOT NULL,
  state VARCHAR(255) NOT NULL,
  email VARCHAR(255) NOT NULL,
  phone VARCHAR(100) NOT NULL,
  PRIMARY KEY (id)
);
```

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
| `CMD ["sh", "-c", "node init-db.js && exec node index.js"]` | Commande de démarrage : crée la table si besoin, **puis** lance l'app (ajout de la phase 5, voir « Créer la table sur un labo neuf ») |

`app/.dockerignore` exclut `node_modules`, le Dockerfile et `docker-compose.yml` de l'image.

### Étape 4 : tester l'image en local (`app/docker-compose.yml`)

**Le problème** : en local, l'app ne peut pas lire le secret AWS. Elle se rabat alors sur MySQL à **`localhost`** (`nodeapp` / `student12` / `STUDENTS`), avec des valeurs codées dans `app/app/config/config.js`.

**La solution** : `docker compose` lance un conteneur **MySQL 8.0** et le conteneur de l'app, avec `network_mode: "service:db"`. Les deux partagent le même réseau, donc `localhost` désigne MySQL pour l'app. MySQL démarre **vide** : c'est `init-db.js`, dans le conteneur de l'app, qui crée la table `students`, exactement comme sur RDS. Le code de l'app n'est pas modifié.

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
- porte **deux security groups** :
  - **`app_sg`**, que le SG de la base autorise déjà sur le port 3306 : le conteneur peut joindre RDS sans nouvelle règle (et SSH admin) ;
  - **`docker_sg`**, qui ouvre le **port 80 à Internet**. Depuis la phase 3, `app_sg` n'accepte le port 80 **que depuis l'ALB**, et l'EC2 Docker n'est pas derrière l'ALB : sans `docker_sg`, `docker_url` serait bloquée ;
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

> Depuis la phase 5, c'est le **pipeline CI/CD** qui pousse l'image et met à jour l'ASG (voir la section suivante). La méthode manuelle ci-dessous ne sert plus que pour l'EC2 Docker.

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

## Phase 5 : pipeline CI/CD (GitHub Actions)

Objectif : **automatiser** le déploiement. À chaque modification de l'application poussée sur `main`, le pipeline construit et teste l'image, la pousse dans ECR, la déploie sur l'Auto Scaling Group sans coupure, puis lance un test de charge.

### Le pipeline (`.github/workflows/cicd.yml`)

```
  push sur main (app/, loadtest/ ou le workflow)   ou   bouton « Run workflow »
        │
        ▼
 1. build-test ──► 2. push-image ──► 3. deploy ──────────────► 4. load-test
    docker compose    docker build      2 → 4 instances           k6 : 50 utilisateurs
    (app + MySQL)     push ECR :        (nouvelle image), puis    pendant ~6 min sur l'ALB
    test : accueil,   <sha> + latest    4 → 2 (les anciennes      + activités de l'ASG
    ajout, liste                        sont supprimées)
```

| Job | Étape du sujet | Ce qu'il fait | Identifiants AWS |
|---|---|---|---|
| **1. build-test** | Build de l'application | Construit l'image et la lance avec MySQL (`docker compose`). Teste l'accueil, ajoute un étudiant `ci-test-<n°>` et vérifie qu'il apparaît dans la liste | Non |
| **2. push-image** | Packaging et push de l'image | Vérifie les identifiants, se connecte à ECR, construit l'image, la pousse avec 2 tags : le **SHA du commit** (7 caractères) et **`latest`** | Oui |
| **3. deploy** | Déploiement de l'app | **Double** le nombre d'instances (2 → 4) : les nouvelles téléchargent l'image `latest`. Attend qu'elles soient `healthy` derrière l'ALB, puis **revient à 2** : l'ASG supprime les **plus anciennes**. Vérifie ensuite l'app via l'ALB (10 à 15 min au total) | Oui |
| **4. load-test** | Test de charge | Lance **k6** (`loadtest/load-test.js`) contre l'ALB, puis affiche les activités de l'ASG (instances ajoutées ?) | Oui |

- Sur une **pull request**, seul le job 1 tourne : on vérifie le code avant la fusion, sans rien déployer.
- Deux exécutions ne tournent jamais en même temps sur la même branche (`concurrency`) : jamais deux déploiements simultanés.

> **Pourquoi pas « instance refresh » ?** C'est la fonction d'AWS faite pour renouveler les instances d'un ASG. Mais AWS Academy l'interdit : `StartInstanceRefresh` est bloqué par une règle de l'organisation (`explicit deny in a service control policy`). On obtient le même résultat, sans coupure, en jouant sur le nombre d'instances voulu (`set-desired-capacity`) et sur l'ordre de suppression (`termination_policies`).

### Changements Terraform pour la phase 5 (`app.tf`, `alb.tf`, `ecr.tf`)

Avant la phase 5, les instances de l'ASG téléchargeaient `code.zip` au démarrage : pousser une nouvelle image ne les mettait pas à jour. Désormais :
- le **launch template** utilise `UserdataScript-docker.sh` (le même script que l'EC2 Docker), avec IMDSv2 et `http_put_response_hop_limit = 2` pour que le conteneur puisse lire le secret ;
- l'ASG référence la **version précise** du launch template (`latest_version`, et non plus `"$Latest"`) : le plan montre quand les nouvelles instances changent de version ;
- **`termination_policies = ["OldestLaunchTemplate", "OldestInstance"]`** : quand l'ASG doit supprimer des instances, il commence par celles d'une ancienne version du launch template, puis par les plus anciennes. C'est ce qui permet au pipeline de retirer les anciennes instances ;
- `health_check_grace_period` passe à **480 s** : installer Docker et télécharger l'image prend 3 à 5 minutes ;
- `deregistration_delay = 30` sur le target group (`alb.tf`) : l'ALB attend 30 s, au lieu de 300 s, avant de retirer une instance. Les requêtes de l'app sont courtes, et les déploiements vont plus vite ;
- une **politique de rétention ECR** ne garde que les **10 dernières images** (chaque exécution du pipeline en ajoute une).

Ces changements Terraform **ne remplacent pas** les instances déjà en service : seules les **nouvelles** instances utilisent l'image Docker. C'est la première exécution du pipeline qui renouvelle les instances existantes. Pour vérifier la version du launch template de chaque instance :

```bash
aws autoscaling describe-auto-scaling-groups --auto-scaling-group-names university-app-asg \
  --query 'AutoScalingGroups[0].Instances[].[InstanceId,LaunchTemplate.Version,HealthStatus]' --output table
```

### Configurer les secrets GitHub

AWS Academy interdit de créer des rôles IAM : impossible d'utiliser OIDC, la méthode recommandée pour connecter GitHub à AWS. Le pipeline utilise donc les identifiants du labo, stockés dans des **secrets GitHub**.

1. Le dépôt est dans l'organisation GitHub **`devops-casa`**. Il faut en être **Owner** pour voir l'onglet **Settings**.
2. **Settings → Secrets and variables → Actions → New repository secret**, 3 fois :

   | Secret | Valeur (depuis `.env`) |
   |---|---|
   | `AWS_ACCESS_KEY_ID` | `aws_access_key_id` |
   | `AWS_SECRET_ACCESS_KEY` | `aws_secret_access_key` |
   | `AWS_SESSION_TOKEN` | `aws_session_token` |

3. ⚠️ À mettre à jour à **chaque Start Lab**, comme les variables HCP. Si on oublie, le job 2 s'arrête avec le message « Identifiants AWS invalides ou labo arrete (voc-cancel-cred) ».

Chaque job qui utilise AWS commence par `.github/scripts/verifier-aws.sh`. Ce script :
- **masque** dans les journaux l'identité AWS (elle contient l'e-mail de l'étudiant) et le numéro de compte : ils s'affichent `***` ;
- **vérifie** les identifiants avec un vrai droit (`ecr describe-repositories`). `aws sts get-caller-identity` ne suffit pas : il répond même quand le labo est arrêté.

> **Le dépôt est public : les journaux du pipeline sont visibles par tous.** GitHub masque automatiquement les secrets. Mais quand un appel est refusé, AWS affiche dans son message d'erreur l'identité complète (`assumed-role/voclabs/user…=prenom.nom@ecole.fr`) : c'est pour ça que le script la masque avant tout autre appel. Si un ancien journal contient une donnée personnelle, le supprimer : **Actions →** l'exécution **→ ⋯ → Delete all logs**.

### Lancer le pipeline et lire les résultats

- **Automatiquement** : à chaque push sur `main` qui modifie `app/`, `loadtest/` ou le workflow.
- **À la main** : onglet **Actions → CI/CD → Run workflow** (branche `main`). Pratique pour la démonstration ou après un Start Lab.

Où regarder dans l'onglet **Actions** :
- le **résumé** de l'exécution : tag de l'image poussée et URL de l'application ;
- le job **4. load-test** : le résumé k6 (`checks`, `http_req_failed`, `http_req_duration` p95, avec ✓ si le seuil est respecté), puis le tableau des **activités de l'ASG**.

Pendant le déploiement, `app_url` reste accessible : on peut rafraîchir la page dans le navigateur pour le montrer.

### Le test de charge (`loadtest/load-test.js`)

- Montée à **50 utilisateurs virtuels** en 1 min, palier de 4 min, descente en 1 min.
- Chaque utilisateur demande `/` et `/supplier-add` en boucle (0,1 s de pause).
- **Seuils** : moins de **1 % d'erreurs** et **95 % des réponses en moins de 2 s**. Sinon, le job échoue.
- La charge peut faire passer le CPU moyen au-dessus de **50 %** : la politique de la phase 3 ajoute alors des instances (visible dans les activités de l'ASG). Ce n'est pas garanti : l'alarme demande 3 minutes consécutives au-dessus du seuil.

> **Pourquoi on ne teste pas `/students/` sous charge ?** L'application ouvre une connexion MySQL **à chaque requête** et ne la ferme jamais (`app/app/models/supplier.model.js`). Sous charge, RDS atteindrait sa limite de connexions (`Too many connections`), et l'app planterait. Le sujet interdit de modifier le code de l'app : on teste donc la couche web (ALB + instances). Le job 3 vérifie quand même une fois que `/students/` lit bien RDS.

Lancer le test à la main (avec Docker) :

```bash
docker run --rm -e BASE_URL="$(terraform output -raw app_url)" \
  -v "$PWD/loadtest:/scripts:ro" grafana/k6 run /scripts/load-test.js
```

### Revenir à la version précédente (rollback)

```bash
git revert <commit fautif>
git push origin main      # le pipeline reconstruit et redéploie la version précédente
```

Chaque image garde aussi son tag `<sha>` dans ECR, ce qui permet de retrouver exactement ce qui a été déployé.

### Résultat de la phase 5

| Exigence du sujet | Réalisation | Validé par |
|---|---|---|
| Configurer un outil CI/CD | **GitHub Actions** (`.github/workflows/cicd.yml`) | Onglet **Actions** |
| Build de l'application | Job 1 : build de l'image + test d'intégration avec MySQL | Job vert, étudiant `ci-test-…` trouvé dans la liste |
| Packaging et push de l'image | Job 2 : push dans ECR, tags `<sha>` et `latest` | `aws ecr list-images --repository-name university-students-app` |
| Déploiement de l'app | Job 3 : renouvellement des instances de l'ASG (2 → 4 → 2), sans coupure | Job vert, app OK via l'ALB, instances sur la dernière version du launch template |
| Test de charge | Job 4 : k6, 50 utilisateurs pendant ~6 min | Seuils ✓ dans le résumé k6 |

---

## Phase 6 : orchestrateur Amazon ECS (type EC2)

Objectif : ne plus lancer Docker avec un script de démarrage, mais laisser un **orchestrateur** décider quoi lancer, où, et le relancer en cas de panne.

```
ALB ──► target group (port 80) ──► instances du cluster ECS « university-cluster » (ASG, 2 AZ)
                                      └─ tâche « students-app » (conteneur, port hôte 80 → 3000)
                                              │ image ◄── ECR        │ secret ◄── Secrets Manager
                                              └─ journaux ──► CloudWatch Logs « /ecs/university-students-app »
```

| Élément (`ecs.tf`) | Rôle |
|---|---|
| `aws_ecs_cluster` | Le cluster ECS |
| AMI Amazon Linux 2023 « ECS-optimized » | Docker et l'agent ECS sont déjà installés. Le `user_data` se limite à `ECS_CLUSTER=…` : l'instance rejoint le cluster |
| `aws_autoscaling_group.ecs_asg` | 2 à 4 instances sur 2 AZ, scaling sur le CPU moyen (50 %). **Non relié à l'ALB** : c'est ECS qui enregistre ses tâches dans le target group |
| `aws_ecs_task_definition` | Image ECR, `memoryReservation` 256 Mo, port 3000 publié sur le port 80 de l'hôte, journaux `awslogs` |
| `aws_ecs_service` (`DAEMON`) | **Une tâche par instance**, enregistrée dans le target group de l'ALB. Quand l'ASG ajoute une instance, ECS y place une tâche ; si une tâche s'arrête, ECS la relance |

**Pourquoi `DAEMON` ?** Le port 80 de l'hôte ne peut servir qu'un conteneur : une seule tâche par instance. Le mode `DAEMON` le garantit, et laisse l'ASG gérer le nombre d'instances (donc la mise à l'échelle), sans service Application Auto Scaling.

**Rôles IAM** : AWS Academy interdit d'en créer. `LabRole` sert de rôle d'exécution (tirer l'image, écrire les logs) et de rôle de tâche (lire `Mydbsecret`). `LabInstanceProfile` sert aux instances.

**Déploiement** (job `deploy` de `cicd.yml`) : `aws ecs update-service --force-new-deployment`, puis `aws ecs wait services-stable`. ECS remplace les tâches **une moitié des instances à la fois** (`deployment_minimum_healthy_percent = 50`) ; chaque nouvelle tâche retélécharge l'image `latest` (`ECS_IMAGE_PULL_BEHAVIOR=always`). La table `students` est créée par `init-db.js` au démarrage du conteneur.

**Migration depuis la phase 5** : `terraform apply` supprime l'ancien ASG Ubuntu (`app_asg`) et crée le cluster. Le site peut être **indisponible quelques minutes** pendant le basculement, le temps que les nouvelles instances rejoignent le cluster, téléchargent l'image et passent `healthy`. **L'image doit déjà être dans ECR.**

```bash
terraform apply
aws ecs describe-services --cluster university-cluster --services university-students-service \
  --query 'services[0].[runningCount,desiredCount]' --output text    # 2 2
aws ecs list-container-instances --cluster university-cluster        # 2 instances
aws logs tail /ecs/university-students-app --since 10m               # « Server is running on port 3000 »
```

Puis ouvrir `app_url` et `app_url/students/`.

---

## Phase 7 (1/2) : surveillance avec CloudWatch

Objectif : savoir **quand** l'application ou la base a un problème, et **où** chercher, sans se connecter aux machines. Tout est dans `monitoring.tf`.

| Élément | Rôle |
|---|---|
| Logs du conteneur | Envoyés dans CloudWatch Logs `/ecs/university-students-app` (phase 6, conservés 14 jours) |
| Filtre de métrique `AppErrors` | Compte les lignes de log contenant `Error`, `error:` ou `echec` |
| 8 alarmes | Erreurs 5xx de l'app, cibles non saines, latence > 1 s, CPU des instances > 80 %, CPU RDS > 80 %, connexions RDS > 45, stockage RDS < 2 Go, erreurs dans les logs |
| Topic SNS `university-alerts` | Reçoit les changements d'état des alarmes. Un abonnement e-mail est créé si la variable `alert_email` est renseignée |
| Tableau de bord `university-dashboard` | Requêtes, erreurs 5xx, temps de réponse (moyenne et p95), cibles saines, CPU, RDS, erreurs des logs, état des alarmes, 50 derniers logs |

**Pourquoi surveiller les connexions RDS ?** L'application ouvre une connexion MySQL à chaque requête sans jamais la fermer (code fourni, non modifiable). Sur une `db.t3.micro`, la limite est d'environ 60 : l'alarme prévient avant que la base refuse les connexions.

**Recevoir les alertes par e-mail** (facultatif) : dans HCP Terraform, workspace `iac-project` → **Variables** → ajouter `alert_email` en catégorie **Terraform variable**, puis lancer le pipeline Terraform (**Run workflow**). Cliquer ensuite sur le lien de confirmation reçu par e-mail. Ne pas utiliser `terraform apply -var alert_email=…` : le pipeline (phase 7, 2/2) ne connaît pas cette valeur et voudrait supprimer l'abonnement au passage suivant.

```bash
terraform output dashboard_url                            # ouvrir le tableau de bord
aws cloudwatch describe-alarms --alarm-name-prefix university- --query "MetricAlarms[].[AlarmName,StateValue]" --output table
```

**Tester une alarme** (sans attendre une vraie panne) :

```bash
aws cloudwatch set-alarm-state --alarm-name university-alb-5xx --state-value ALARM --state-reason "test"
```

Elle repasse seule à `OK` à la prochaine évaluation. Pour la voir réagir à la charge, lancer le job `load-test` du pipeline et regarder le tableau de bord.

**Limites** : alarmes évaluées toutes les 5 minutes (métriques EC2 de base), logs conservés 14 jours, pas de métriques par conteneur (Container Insights, payant).

---

## Phase 7 (2/2) : CI/CD du code Terraform

Deuxième amélioration : on ne lance plus `terraform apply` depuis son Mac pour modifier l'infrastructure partagée. Chaque modification passe par une pull request :
- le code est vérifié automatiquement ;
- le plan est affiché dans la PR ;
- la fusion dans `main` l'applique.

```
PR vers main ──► 1. Qualité ──► 2. Plan (simulation dans HCP)            → résultat lisible dans la PR
merge main   ──► 1. Qualité ──► 3. Apply : plan → garde-fou → apply       → infrastructure à jour
```

### Le pipeline (`.github/workflows/terraform.yml`)

| Job | Quand | Ce qu'il fait |
|---|---|---|
| **1. Qualité** | PR et `main`, sans aucun secret | `terraform fmt -check` (format). `terraform init -backend=false` puis `terraform validate` (syntaxe et références). **Checkov** : rapport de sécurité, qui ne bloque pas le pipeline (voir plus bas). |
| **2. Plan** | PR (branches du dépôt) | `terraform plan` dans HCP Terraform : une simulation, qui **ne modifie rien**. Le résumé (`Plan: X to add, Y to change, Z to destroy` + lien vers l'exécution HCP) s'affiche en haut de la page du job. |
| **3. Apply** | Push sur `main`, ou **Run workflow** | `terraform plan`, puis le **garde-fou**, puis `terraform apply -auto-approve`. S'il n'y a aucun changement, rien n'est appliqué. |

Le pipeline ne se lance que si un fichier d'infrastructure change : `*.tf`, `.terraform.lock.hcl`, `.terraformignore`, `UserdataScript-*.sh`, le workflow ou son script. Le pipeline de l'application (`cicd.yml`) reste séparé.

**Où tourne Terraform ?** Pas dans GitHub. `plan` et `apply` s'exécutent **dans HCP Terraform** (workspace `iac-project`), comme depuis nos Mac, avec les identifiants AWS du workspace. GitHub n'a donc **aucun identifiant AWS** pour Terraform : il a seulement un jeton HCP (`TF_API_TOKEN`). Avantages :
- le state reste au même endroit ;
- HCP verrouille le workspace : jamais deux applies en même temps ;
- chaque exécution est gardée dans l'historique d'HCP.

**Garde-fou contre les suppressions.** L'apply est automatique, sauf si le plan **supprime ou remplace** au moins une ressource (`N to destroy` supérieur à 0). Dans ce cas, le job s'arrête **avant** l'apply, avec le message « Le plan supprime N ressource(s) ». Une suppression peut faire perdre des données (RDS). Il faut donc :
1. lire le plan ;
2. relancer à la main : **Actions → Terraform → Run workflow**, branche `main`, case **`autoriser_suppressions`** cochée.

**Journaux publics.** Le dépôt est public, et une erreur AWS peut afficher l'ARN de la session du labo, qui contient l'e-mail de l'étudiant.
- Les commandes `plan` et `apply` passent donc par `.github/scripts/terraform-masque.sh`, qui remplace par `***` les e-mails et les numéros de compte AWS (12 chiffres).
- Le détail complet reste visible dans HCP, réservé aux membres de l'organisation.

### Configuration (une seule fois)

1. **Jeton HCP** :
   - va sur app.terraform.io → avatar → **Account settings → Tokens → Create an API token** ;
   - description : `github-actions`, expiration : 30 jours ;
   - copie le jeton : il n'est affiché qu'une fois.
2. **Secret GitHub** : **Settings → Secrets and variables → Actions → New repository secret**, nom `TF_API_TOKEN`, valeur : le jeton.
3. **Conseillé : protéger `main`** :
   - **Settings → Rules → Rulesets → New branch ruleset**, cible `main` ;
   - coche **Require status checks to pass**, puis ajoute « 1. Qualite (format, validation, securite) » et « 2. Plan (simulation dans HCP Terraform) ».

   Comme l'apply est automatique, c'est la relecture du plan dans la PR qui sert de contrôle.

Les identifiants AWS restent dans les variables du workspace HCP (voir « Déploiement ») : après un Start Lab, on les met à jour comme d'habitude.

### Au quotidien

1. Créer une branche, modifier les `.tf`, lancer `terraform fmt -recursive`, pousser, ouvrir une PR.
2. Dans la PR, vérifier que les jobs 1 et 2 sont verts. Ouvrir le job **2. Plan** et lire le résumé. Le plan complet est dans le journal du job et dans HCP.
3. Fusionner : le job **3. Apply** applique les changements. Vérifier qu'il est vert.

Un `terraform plan` en local reste possible, et utile avant de pousser. En revanche, on évite les `terraform apply` en local : c'est le rôle du pipeline.

Si une PR change à la fois l'app et l'infrastructure, les deux pipelines tournent en parallèle : la nouvelle image peut être déployée avant la fin de l'apply.

### Démonstration

La PR de la phase 7 contient un petit changement réel : dans `ecs.tf`, la rétention des journaux CloudWatch de l'app passe de 7 à 14 jours.

| Étape | Résultat attendu |
|---|---|
| PR ouverte | 1. Qualité ✅ et 2. Plan ✅, avec `Plan: 0 to add, 1 to change, 0 to destroy.` |
| PR fusionnée | 3. Apply ✅, avec `Apply complete! Resources: 0 added, 1 changed, 0 destroyed.` |
| Vérification | `aws logs describe-log-groups --log-group-name-prefix /ecs/university --query 'logGroups[0].retentionInDays'` affiche `14` |
| **Run workflow** sans changement | « Aucun changement : rien a appliquer » |

### Rapport de sécurité Checkov

Checkov 3.4.15 donne **61 contrôles réussis et 44 à revoir**, sur 46 ressources. Le job n'échoue pas (`--soft-fail`) : c'est un état des lieux de départ. Les points relevés, et pourquoi on les accepte dans ce POC :

| Points relevés | Pourquoi on les accepte ici | En production |
|---|---|---|
| ALB en HTTP, sans HTTPS (`CKV_AWS_2`, `CKV2_AWS_20`, `CKV_AWS_103`, `CKV_AWS_378`) | Pas de nom de domaine dans le labo, donc pas de certificat | Certificat ACM et redirection de HTTP vers HTTPS |
| RDS : ni Multi-AZ, ni sauvegardes, ni protection contre la suppression, ni journaux, ni monitoring avancé, ni authentification IAM (`CKV_AWS_157`, `133`, `293`, `129`, `118`, `161`, `226`, `CKV2_AWS_60`) | POC à moindre coût, qu'on doit pouvoir détruire facilement | Multi-AZ, sauvegardes de 7 jours ou plus, `deletion_protection` |
| Pas de chiffrement par une clé KMS dédiée pour ECR, le secret, les journaux et le topic SNS des alertes (`CKV_AWS_136`, `149`, `158`, `26`) | Le chiffrement par défaut d'AWS est déjà actif. Une clé KMS coûte environ 1 $/mois chacune | Clés KMS gérées |
| Réseau : SSH et HTTP ouverts à tous, sortie libre, IP publiques, groupe de sécurité par défaut, pas de flow logs, règles sans description (`CKV_AWS_24`, `260`, `382`, `130`, `88`, `CKV2_AWS_12`, `CKV2_AWS_11`, `CKV_AWS_23`) | Pas de NAT Gateway (environ 32 $/mois) : les instances ont besoin d'une IP publique. L'ALB doit être public | Subnets privés avec NAT ou endpoints VPC, Session Manager au lieu de SSH |
| ALB : pas de WAF, pas de journaux d'accès, pas de protection contre la suppression, en-têtes invalides acceptés (`CKV2_AWS_28`, `CKV_AWS_91`, `150`, `131`) | Coût du WAF et simplicité du POC | WAF et journaux d'accès dans S3 |
| ECS et EC2 : même rôle pour l'exécution et la tâche, système de fichiers modifiable, pas de Container Insights, IMDS avec 2 sauts, pas de monitoring détaillé, EBS (`CKV_AWS_249`, `336`, `65`, `341`, `126`, `135`, `8`) | AWS Academy impose `LabRole`. Les 2 sauts IMDS sont **nécessaires** pour que le conteneur lise le secret | Rôles séparés, Container Insights |
| Divers : tags ECR modifiables, pas de rotation du secret, journaux gardés moins d'un an (`CKV_AWS_51`, `CKV2_AWS_57`, `CKV_AWS_338`) | Le déploiement utilise le tag `latest`. L'app ne lit le secret qu'au démarrage | Tags immuables (SHA du commit), rotation avec redémarrage des tâches |

### Résultat de la CI/CD Terraform

| Besoin | Réponse |
|---|---|
| Vérifier le code d'infrastructure avant de l'appliquer | Job 1 : format, validation et rapport de sécurité, à chaque PR |
| Savoir ce qui va changer avant de fusionner | Job 2 : plan HCP résumé dans la PR |
| Déployer l'infrastructure sans action manuelle | Job 3 : apply automatique sur `main` |
| Éviter une perte de données par erreur | Garde-fou : pas d'apply automatique si le plan supprime une ressource |
| Aucun identifiant AWS dans GitHub pour Terraform, rien de personnel dans les journaux | Jeton HCP seulement, journaux masqués |

---

## Vérifications (démonstration)

| Test | Commande / action | Résultat attendu |
|---|---|---|
| Le secret existe | `aws secretsmanager get-secret-value --secret-id Mydbsecret --query SecretString --output text` | JSON avec `user`, `password`, `host`, `db` |
| RDS n'est pas public | `aws rds describe-db-instances --query 'DBInstances[].PubliclyAccessible'` | `false` |
| RDS injoignable depuis Internet | `nc -zv -G 5 $(terraform output -raw rds_address) 3306` | **échec** (timeout) |
| L'app lit bien le secret | sur une instance de l'ASG ou l'EC2 Docker : `sudo docker logs students-app 2>&1 \| grep -i "secrets not found"` | aucune ligne |
| Phases 2 et 3 fonctionnelles | navigateur sur `app_url` (DNS de l'ALB) | afficher, ajouter, modifier, supprimer un étudiant |
| Répartition de charge | console EC2 → **Target Groups** → `university-app-tg` → **Targets** | **2 cibles `healthy`**, dans 2 AZ |
| Haute disponibilité | terminer une instance de l'ASG dans la console | le site reste accessible via l'ALB, et l'ASG relance une nouvelle instance |
| Les instances ne sont pas exposées directement | `curl http://<IP publique d'une instance ASG>` | **échec** : le port 80 n'est ouvert que depuis l'ALB |
| Image testée en local | `docker compose up --build` dans `app/`, puis http://localhost:8080 | CRUD OK |
| Image dans ECR | `aws ecr list-images --repository-name university-students-app` | tags `latest` et `v1` |
| Conteneur sur EC2 | sur l'EC2 Docker : `sudo docker ps` et `sudo docker logs students-app` | `Up`, `Server is running on port 3000` |
| Phase 4 fonctionnelle | navigateur sur `docker_url` | mêmes données que `app_url` (RDS), CRUD OK |
| L'ASG lance l'image Docker | `aws autoscaling describe-auto-scaling-groups --auto-scaling-group-names university-app-asg --query 'AutoScalingGroups[0].Instances[].LaunchTemplate.Version'` après le premier pipeline | toutes les instances sur la **dernière** version |
| Pipeline CI/CD | onglet **Actions → CI/CD** | 4 jobs verts |
| Image poussée par le pipeline | `aws ecr list-images --repository-name university-students-app` | un tag égal au SHA court du commit |
| Déploiement sans coupure | rafraîchir `app_url` pendant le job **3. deploy** | la page répond toujours |
| Test de charge | résumé k6 du job **4. load-test** | seuils ✓ (`http_req_failed` < 1 %, p95 < 2 s) |
| Pipeline Terraform sur une PR | onglet **Actions → Terraform**, ou bas de la PR | **1. Qualité** et **2. Plan** verts, résumé `Plan: …` affiché dans le job |
| Apply automatique | fusion d'une PR qui modifie un `.tf` | **3. Apply** vert, exécution « Applied » dans HCP |

---

## Choix techniques

| Exigence | Réponse |
|---|---|
| Base inaccessible depuis Internet | RDS dans des **subnets privés** sans route vers l'Internet Gateway, avec `publicly_accessible = false` |
| Accès uniquement par les bons ports | SG chaînés : Internet → **ALB (80)** → **`app_sg` (80, depuis l'ALB seulement)** → **`db_sg` (3306, depuis `app_sg` seulement)** |
| Pas d'identifiants en dur | Mot de passe généré par `random_password`, stocké dans **Secrets Manager**, lu via le rôle IAM `LabInstanceProfile` |
| Découplage | L'app et la base sont indépendantes : on ajoute ou retire des serveurs web sans toucher à la base |
| Charge équilibrée | **ALB** qui répartit les requêtes entre les instances saines (health check sur `/`) |
| Haute disponibilité | **ASG sur 2 AZ** (minimum 2 instances), health check **ELB** : une instance en panne est remplacée automatiquement |
| Mise à l'échelle | Politique **target tracking** : le CPU moyen est maintenu autour de **50 %**, entre 2 et 4 instances |
| Facilement déployable | Image Docker unique, versionnée par tags dans **ECR**, avec un scan de vulnérabilités à chaque push |
| Sécurité du conteneur | Utilisateur **non-root**, image **alpine** légère, IMDSv2 obligatoire |
| Déploiement automatisé | **GitHub Actions** : le code est déjà sur GitHub, c'est gratuit pour un dépôt public, et ça ne demande aucune ressource AWS en plus |
| Déploiement sans coupure | On **double** les instances, on attend qu'elles soient saines, puis on revient au nombre initial en supprimant les plus anciennes : il y a toujours au moins 2 instances derrière l'ALB. (« Instance refresh » est interdit par AWS Academy.) |
| Traçabilité des versions | Chaque image porte le **SHA du commit** ; `latest` désigne la dernière image déployée |
| Connexion GitHub → AWS | Secrets GitHub avec les identifiants du labo. OIDC serait préférable, mais AWS Academy interdit de créer des rôles IAM |
| CI/CD de l'infrastructure | GitHub Actions pilote HCP Terraform par la CLI, au lieu de relier le workspace au dépôt (mode « VCS » d'HCP). Ainsi, on garde `terraform plan` en local, on a un seul outil de CI pour l'app et l'infra, et on fait passer fmt, validate et Checkov avant le plan |
| Pas d'apply sans contrôle | Plan dans chaque PR. L'apply sur `main` est automatique, mais seulement si rien n'est supprimé (garde-fou) |
| Coûts | `t2.micro`, `db.t3.micro` mono-AZ, **pas de NAT Gateway**, pas de sauvegardes automatiques (POC) |

### Points d'attention dans le code
- Le nom du secret (`Mydbsecret`) et la région (`us-east-1`) sont **codés en dur dans l'application** : il ne faut pas les changer.
- Le champ `host` du secret utilise `aws_db_instance.students.address` (l'hôte seul), **pas** `.endpoint`, qui ajoute `:3306` et casserait la connexion.
- L'application lit le secret **une seule fois au démarrage**. C'est pourquoi les EC2 ont un `depends_on` sur la version du secret. Si on modifie le secret, il faut redémarrer l'EC2 ou le conteneur.
- `recovery_window_in_days = 0` : sinon le nom `Mydbsecret` reste bloqué plusieurs jours après un `destroy`.
- Si l'application ne peut pas lire le secret, elle se rabat **sans erreur visible** sur `localhost`, et les variables `APP_DB_*` sont écrasées par ce repli.
- **Blocs `moved` (`main.tf`)** : en phase 3, `aws_subnet.public_subnet` est passé de 1 à 2 exemplaires (`count = 2`), donc son adresse dans le state est devenue `public_subnet[0]`. Sans `moved`, Terraform voudrait **détruire et recréer** le subnet existant, avec les EC2 qu'il contient. Ces blocs n'ont aucun effet sur une infrastructure créée de zéro.
- **`ignore_changes = [ami]` sur l'EC2 Docker** (`docker-server.tf`) : l'AMI Ubuntu est cherchée avec `most_recent`. Sans cette règle, chaque nouvelle image publiée par Canonical ferait **remplacer** l'instance au plan suivant, et le garde-fou du pipeline Terraform bloquerait l'apply automatique. Pour passer volontairement à la nouvelle image : `terraform apply -replace=aws_instance.docker_server`.
- **Ne pas modifier la `description` d'un security group déjà déployé** : sur AWS, ce champ force la **recréation** du SG. Pour `db_sg`, attaché à RDS, l'apply resterait bloqué (`DependencyViolation`). On peut par contre modifier librement les règles et leurs descriptions.

---

## Estimation des coûts (us-east-1, à la demande, approximatif)

| Ressource | Coût mensuel estimé |
|---|---|
| 3 × EC2 `t2.micro` (2 dans l'ASG + l'EC2 Docker) | ~25 $ |
| Application Load Balancer | ~18 $ |
| RDS `db.t3.micro` + 20 Go gp2 | ~15 $ |
| 5 IPv4 publiques (3 EC2 + 2 pour l'ALB) | ~18 $ |
| Secrets Manager (1 secret) | ~0,40 $ |
| ECR (10 images au maximum, environ 100 Mo chacune) | ~0,10 $ |
| GitHub Actions | 0 $ (gratuit pour un dépôt public) |
| HCP Terraform | 0 $ (offre gratuite) |
| **Total** | **~77 $ / mois** |

Pistes d'économie : supprimer l'EC2 Docker une fois la phase 4 démontrée (−12 $), et l'ASG peut descendre à 1 instance hors période de pointe (mais on perd alors la redondance sur 2 AZ).

---

## Dépannage

| Symptôme | Cause / solution |
|---|---|
| `voc-cancel-cred`, `ExpiredToken` | Le labo a été redémarré : mettre à jour `.env`, `~/.aws/credentials` **et** les variables HCP |
| `Can't connect to local MySQL server` | Les serveurs d'application n'ont pas de MySQL local (normal) : se connecter à RDS avec `-h <rds_address>` (voir « Se connecter à la base RDS ») |
| Le plan veut détruire et recréer `aws_subnet.public_subnet`, ou erreur `InvalidSubnet.Conflict` | Les blocs `moved` manquent dans `main.tf` |
| Le plan affiche `-/+` (« must be replaced ») sur un security group, ou l'apply reste bloqué sur `DependencyViolation` | La `description` du SG a été modifiée : remettre l'ancienne valeur |
| `docker_url` ne répond pas, alors que le conteneur tourne | L'EC2 Docker doit porter `docker_sg` (port 80 public) : `app_sg` n'accepte le port 80 que depuis l'ALB |
| `app_url` (ALB) renvoie `502` ou `503` juste après l'`apply` | Les instances de l'ASG démarrent encore : attendre environ 5 minutes que les cibles passent `healthy` |
| Plan en erreur avec `AccountIDs mismatch`, `is not a valid load balancer ARN` ou `no resource-based policy allows`, et des « Drift detected (delete) » partout | Le state du workspace contient les ressources d'**un autre compte AWS** que celui des variables HCP (state d'un autre labo poussé dans `iac-project`). Ne **pas** faire d'apply. Retrouver la bonne version dans HCP → **States**, la télécharger, lui donner le `lineage` du state actuel et un `serial` plus grand, puis `terraform state push <fichier>`. Si le workspace reste verrouillé après un échec : `terraform force-unlock devops-casa/iac-project` |
| `terraform init` ne trouve plus le state, ou le plan veut tout recréer | Le bloc `cloud` de `terraform.tf` a été mis en commentaire : le réactiver |
| La page « Students » affiche « There was an error » | Dans l'ordre : table absente (`sudo docker logs students-app 2>&1 \| grep init-db` doit afficher `table students prete`), puis secret non lu (`Secrets not found` dans le log), puis règle de SG |
| Journal : `[init-db] base pas encore prete (essai …)` en boucle | Le conteneur n'arrive pas à joindre RDS : vérifier que l'instance porte `app_sg` et que RDS est `available`. Après 30 essais, le conteneur s'arrête et Docker le relance (`--restart always`) |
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
| Pipeline : « Identifiants AWS invalides ou labo arrete (voc-cancel-cred) », ou `explicit deny in an identity-based policy: …voc-cancel-cred` | La session du labo est terminée (fin du temps ou « End Lab ») : **Start Lab**, mettre à jour les identifiants aux 4 endroits (dont les 3 secrets GitHub), puis **Re-run failed jobs** |
| `AccessDenied` sur `autoscaling:StartInstanceRefresh` (« explicit deny in a service control policy ») | AWS Academy interdit « instance refresh » : ne pas mettre de bloc `instance_refresh` dans `aws_autoscaling_group`. Le pipeline renouvelle les instances autrement (job 3) |
| Pipeline, job 3 : délai dépassé à l'étape 2/3 | Les nouvelles instances ne deviennent pas `healthy`. Le site continue de tourner sur les anciennes instances. Regarder le tableau affiché par l'étape « si échec », puis lire `/var/log/cloud-init-output.log` sur une nouvelle instance (Session Manager, voir la phase 4). Après correction, relancer le workflow |
| Pipeline, job 4 : seuil k6 non respecté (✗) | L'app est trop lente ou renvoie des erreurs sous charge : regarder les cibles du target group et le CPU des instances dans la console |
| Le pipeline ne se lance pas après un push | Le push ne modifiait ni `app/`, ni `loadtest/`, ni le workflow (filtre `paths`) : utiliser **Run workflow** |
| Erreurs `Too many connections` sur RDS | L'app ne ferme pas ses connexions MySQL : ne pas faire de test de charge sur `/students/` |
| Pipeline Terraform : « Secret TF_API_TOKEN manquant », ou erreur `401 Unauthorized` / `Required token could not be found` pendant `terraform init` | Le jeton HCP est absent ou expiré : en créer un nouveau (**Account settings → Tokens**) et mettre à jour le secret `TF_API_TOKEN` |
| Pipeline Terraform : `ExpiredToken` ou `voc-cancel-cred` pendant le plan | Ce sont les identifiants AWS **du workspace HCP** : Start Lab, mettre à jour les 3 variables HCP, puis **Re-run jobs** |
| Pipeline Terraform, job 1 : « Code mal formate » | Lancer `terraform fmt -recursive` en local, puis committer et pousser |
| Pipeline Terraform, job 3 : « Le plan supprime N ressource(s) » | Le garde-fou s'est déclenché : lire le plan. Si la suppression est voulue, **Run workflow** (branche `main`) avec `autoriser_suppressions` coché. Sinon, corriger le code dans une nouvelle PR |
| Pipeline Terraform : le plan reste longtemps « en attente » | Une autre exécution occupe le workspace HCP (apply local ou autre PR) : celle-ci passera ensuite. La file d'attente est visible dans HCP → **Runs** |
| Le pipeline Terraform ne se lance pas | Le push ne modifiait aucun fichier d'infrastructure (filtre `paths`) : utiliser **Run workflow** |

---

## Nettoyage

```bash
terraform destroy     # supprime aussi le dépôt ECR et ses images (force_delete)
```

---

## Travail en équipe (git)

Le dépôt est dans l'organisation GitHub **`devops-casa`** : https://github.com/devops-casa/terraform-project. Chaque phase est développée sur sa propre branche, puis fusionnée dans `main` par une pull request.

Si ton dépôt local pointe encore vers l'ancienne adresse (`Yani-sup2vinci/terraform-project`) :

```bash
git remote set-url origin https://github.com/devops-casa/terraform-project.git
```

| Branche | Contenu |
|---|---|
| `main` | Phases fusionnées |
| `phase-2` | Découplage RDS + Secrets Manager (fusionnée par la PR #1) |
| `phase-3` | Haute disponibilité : ALB + Auto Scaling (fusionnée par la PR #2) |
| `phase-4` | Packaging Docker + ECR (fusionnée par la PR #3) |
| `fix/integration-main` | Corrections après fusion : bloc `cloud`, blocs `moved`, descriptions des SG, `docker_sg` (fusionnée par la PR #4) |
| `phase-5` | Pipeline CI/CD GitHub Actions + l'ASG lance l'image Docker |
| `phase-6` | Orchestrateur Amazon ECS (fusionnée par la PR #8) |
| `phase-7-terraform-cicd` | Pipeline CI/CD du code Terraform |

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

> **Avant de fusionner une PR** : lancer `terraform plan` sur l'infrastructure existante, et pas seulement sur un labo vide. Un changement qui passe sur un labo neuf peut détruire des ressources sur une infrastructure déjà déployée (renommage d'une ressource, `count` ajouté, `description` de SG modifiée…). Depuis la phase 7, le job **2. Plan** fait ce plan automatiquement dans chaque PR qui touche à l'infrastructure.
>
> **Ne pas désactiver le bloc `cloud`** dans `terraform.tf` : c'est lui qui relie le code au state de l'infrastructure.
>
> **Un seul labo par workspace** : avant de lancer `terraform apply`, vérifier que les variables AWS du workspace HCP sont bien celles du labo qui contient l'infrastructure. Pour tester dans un autre labo, créer un autre workspace.
>
> **Ne jamais faire `terraform state push` dans `iac-project`** avec le state d'un autre workspace ou d'un autre labo : Terraform ne retrouverait plus l'infrastructure (c'est arrivé le 17/12, voir « Dépannage »). L'infrastructure officielle est dans **un seul** labo, celui dont les identifiants sont dans les variables du workspace ; pour tester dans son propre labo, chacun utilise **son propre workspace**.

---

## Sécurité du dépôt

- **Ne jamais committer** `.env`, `*.tfstate` ou `*.pem` (déjà listés dans `.gitignore`).
- Le state contient le mot de passe de la base. Il est stocké chiffré dans HCP Terraform.
- `.terraformignore` empêche l'envoi de `.env`, du state local et de `app/node_modules/` vers HCP Terraform lors des runs distants.

## Limites connues et pistes d'amélioration

- RDS mono-AZ sans sauvegarde : en production, il faudrait `multi_az = true`, `backup_retention_period ≥ 7` et `deletion_protection = true`.
- SSH ouvert à `0.0.0.0/0` : à restreindre via la variable `admin_cidr`, ou à remplacer par SSM Session Manager.
- HTTP uniquement (pas de HTTPS ni d'authentification), comme le permet le sujet.
- Les instances démarrent sur le tag `latest`, qui est modifiable. Le pipeline pousse aussi un tag par commit (SHA). En production, on déploierait ce tag précis, avec des tags immuables (`image_tag_mutability = "IMMUTABLE"`), par exemple en passant `image_tag` à Terraform depuis le pipeline.
- Les identifiants du pipeline expirent à chaque session AWS Academy : en production, on utiliserait **OIDC** (rôle IAM assumé par GitHub, sans identifiants stockés).
- Le test de charge ne couvre pas les pages qui utilisent la base, à cause de la fuite de connexions MySQL de l'app (voir la phase 5).
- Le pipeline ne met pas à jour l'EC2 Docker de la phase 4 : c'est une machine de test, qu'on peut supprimer pour économiser environ 12 $/mois.
- Pipeline Terraform (phase 7) :
  - le jeton `TF_API_TOKEN` est un jeton **personnel** : il est lié au compte d'un membre de l'équipe et expire. Un jeton dédié au pipeline (jeton d'équipe) serait préférable ;
  - Checkov est en mode rapport seulement. Une fois les points corrigés, ou acceptés explicitement avec `#checkov:skip`, on le rendrait bloquant ;
  - l'apply refait son propre plan. Un changement fait entre-temps en dehors du pipeline (console AWS) serait donc aussi appliqué. Avec un plan sauvegardé (`terraform plan -out`, « saved plan » HCP), on appliquerait exactement le plan relu.
- L'application utilise **AWS SDK for JavaScript v2**, dont le support est terminé. Passer à la v3 demanderait de modifier le code de l'app, ce que le sujet interdit.
- Les instances de l'ASG sont dans des subnets **publics**, avec une IP publique, pour télécharger les paquets sans NAT Gateway (environ 32 $/mois de plus). Elles ne sont pas joignables directement en HTTP, puisque le port 80 n'est ouvert que depuis l'ALB. En production : subnets privés + NAT Gateway, ou endpoints VPC.