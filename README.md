# Application web « Dossiers étudiants » sur AWS avec Terraform

Preuve de concept (POC) pour l'Université Exemple : héberger l'application web des dossiers étudiants sur AWS, de façon **hautement disponible, scalable, sécurisée et économique**, en suivant les bonnes pratiques du AWS Well-Architected Framework.

Toute l'infrastructure est décrite en **Terraform** et déployée dans un labo **AWS Academy** (région `us-east-1`).

---

## Les phases du projet

| Phase | Objectif | Fichiers principaux |
|---|---|---|
| **1** | Application web de base : app Node.js + MySQL sur **une seule** EC2 | `main.tf`, `UserdataScript-phase-2.sh` |
| **2** | **Découplage** : base de données sur **Amazon RDS**, identifiants dans **Secrets Manager**, app sur une nouvelle EC2 | `network-phase2.tf`, `security-phase2.tf`, `rds.tf`, `secrets.tf`, `app.tf`, `UserdataScript-phase-3.sh` |
| 3 | Haute disponibilité : Load Balancer + Auto Scaling | *à venir* |
| 4 | Conteneurisation (Dockerfile + ECR) | *à venir* |
| 5 | Pipeline CI/CD | *à venir* |
| 6 | Orchestrateur (ECS / EKS) | *à venir* |
| 7 | Améliorations (monitoring, authentification…) | *à venir* |

> Les scripts AWS sont numérotés autrement que nos phases : `UserdataScript-phase-2.sh` correspond à **notre phase 1**, `UserdataScript-phase-3.sh` à **notre phase 2**.

---

## Architecture (phase 2)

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
     └─ EC2 « university-app-server »      (phase 2 : app seule)
             │  1) lit le secret « Mydbsecret » ──► AWS Secrets Manager
             │  2) se connecte à MySQL (port 3306)
             ▼
  Subnet PRIVÉ 10.0.2.0/24 (us-east-1a) ── RDS MySQL 8.0 « university-students-db »
  Subnet PRIVÉ 10.0.3.0/24 (us-east-1b) ── (exigé par le DB subnet group : 2 AZ)
```

### Flux au démarrage du serveur d'application
1. L'EC2 démarre et le script `UserdataScript-phase-3.sh` installe Node.js et l'application (**sans MySQL, sans mot de passe**).
2. L'application demande le secret `Mydbsecret` à Secrets Manager. L'EC2 y a droit grâce au rôle IAM `LabInstanceProfile`.
3. Le secret renvoie `{ "user", "password", "host", "db" }`.
4. À chaque requête, l'application se connecte à RDS. Le pare-feu de RDS n'accepte que le serveur d'application.

---

## Contenu du dépôt

| Fichier | Rôle |
|---|---|
| `terraform.tf` | Version de Terraform, providers (`aws`, `random`) et backend HCP Terraform |
| `variables.tf` | Paramètres modifiables (région, CIDR, type d'instance, taille RDS…) |
| `outputs.tf` | Valeurs affichées après le déploiement (URL, adresse RDS…) |
| `main.tf` | **Phase 1** : VPC, Internet Gateway, subnet public, SG web, EC2 app + MySQL |
| `UserdataScript-phase-2.sh` | Script de démarrage de l'EC2 de la phase 1 |
| `network-phase2.tf` | 2 subnets privés, table de routage privée (sans Internet), DB subnet group |
| `security-phase2.tf` | SG du serveur d'application et SG de la base |
| `rds.tf` | Mot de passe aléatoire + instance RDS MySQL |
| `secrets.tf` | Secret `Mydbsecret` (identifiants de la base) |
| `app.tf` | EC2 du serveur d'application (phase 2) |
| `UserdataScript-phase-3.sh` | Script de démarrage de l'EC2 de la phase 2 (sans MySQL) |
| `.terraformignore` | Fichiers **non envoyés** à HCP Terraform (`.env`, state…) |

---

## Prérequis

- Terraform ≥ 1.2 et AWS CLI v2 installés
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

Le state est stocké dans HCP Terraform (organisation `devops-casa`, projet « Projet Terraform »). Le plan et l'apply sont exécutés à distance (mode **Remote**).

> **Règle d'équipe : un workspace par labo AWS.** Chaque membre travaille dans son propre compte AWS Academy. Deux comptes ne doivent **jamais** partager un workspace.
> - `iac-project` : labo de la phase 1
> - `iac-project-phase2` : labo de la phase 2

1. `terraform login`
2. Dans `terraform.tf`, vérifie le nom du workspace (`iac-project-phase2` pour la phase 2).
3. Dans l'interface HCP, ouvre le workspace puis **Variables** et ajoute 3 variables de catégorie **Environment variable**, cochées **Sensitive** :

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
terraform plan        # premier déploiement : 20 to add (7 phase 1 + 13 phase 2)
terraform apply       # environ 10 minutes (RDS est long à créer)
terraform output
```

Après un « End Lab » puis un « Start Lab », les IP publiques des EC2 changent. Pour les mettre à jour :

```bash
terraform apply -refresh-only
```

---

## Migration des données vers RDS (Script-3)

L'application ne crée pas la table `students` : elle est créée dans RDS par la migration.

1. Sur le site de la phase 1 (`web_url`), ajoute quelques étudiants.
2. Récupère le mot de passe RDS :
   ```bash
   aws secretsmanager get-secret-value --secret-id Mydbsecret --query SecretString --output text
   ```
3. Connecte-toi à l'EC2 de la **phase 1** : console EC2, instance `university-poc-web-server`, **Connect → EC2 Instance Connect**. L'invite affiche l'IP privée `phase1_private_ip`.
4. Lance l'export puis l'import :
   ```bash
   sudo mysqldump -u root --databases STUDENTS --set-gtid-purged=OFF > data.sql
   mysql -h <rds_address> -u nodeapp -p STUDENTS < data.sql
   mysql -h <rds_address> -u nodeapp -p -e "SELECT * FROM STUDENTS.students;"
   ```
5. **Ferme l'accès temporaire** : dans `security-phase2.tf`, supprime le bloc `ingress` marqué `TEMPORAIRE` (accès MySQL depuis l'EC2 de la phase 1), puis lance `terraform apply`.

> **Cloud9** : le sujet propose AWS Cloud9 pour lancer ces commandes. Ce service n'est plus ouvert aux nouveaux comptes depuis 2024. À défaut, on utilise CloudShell, la CLI locale et EC2 Instance Connect.

---

## Vérifications (démonstration)

| Test | Commande / action | Résultat attendu |
|---|---|---|
| Le secret existe | `aws secretsmanager get-secret-value --secret-id Mydbsecret --query SecretString --output text` | JSON avec `user`, `password`, `host`, `db` |
| RDS n'est pas public | `aws rds describe-db-instances --query 'DBInstances[].PubliclyAccessible'` | `false` |
| RDS injoignable depuis Internet | `nc -zv -G 5 $(terraform output -raw rds_address) 3306` | **échec** (timeout) |
| L'app lit bien le secret | sur l'EC2 app : `sudo grep -i "secrets not found" /var/log/cloud-init-output.log` | aucune ligne |
| Fonctionnel | navigateur sur `app_url` | afficher, ajouter, modifier, supprimer un étudiant |

---

## Choix techniques

| Exigence | Réponse |
|---|---|
| Base inaccessible depuis Internet | RDS dans des **subnets privés** sans route vers l'Internet Gateway, avec `publicly_accessible = false` |
| Accès uniquement par les bons ports | SG chaînés : la base accepte le **3306 seulement depuis le SG de l'app**, l'app expose le **80** |
| Pas d'identifiants en dur | Mot de passe généré par `random_password`, stocké dans **Secrets Manager**, lu via le rôle IAM `LabInstanceProfile` |
| Découplage | L'app et la base sont indépendantes : on pourra ajouter N serveurs web (phase 3) sans toucher à la base |
| Coûts | `t2.micro`, `db.t3.micro` mono-AZ, **pas de NAT Gateway**, pas de sauvegardes automatiques (POC) |

### Points d'attention dans le code
- Le nom du secret (`Mydbsecret`) et la région (`us-east-1`) sont **codés en dur dans l'application** : il ne faut pas les changer.
- Le champ `host` du secret utilise `aws_db_instance.students.address` (l'hôte seul), **pas** `.endpoint`, qui ajoute `:3306` et casserait la connexion.
- L'application lit le secret **une seule fois au démarrage**. C'est pourquoi l'EC2 a un `depends_on` sur la version du secret. Si on modifie le secret, il faut redémarrer l'EC2.
- `recovery_window_in_days = 0` : sinon le nom `Mydbsecret` reste bloqué plusieurs jours après un `destroy`.
- Si l'application ne peut pas lire le secret, elle se rabat **sans erreur visible** sur `localhost`.

---

## Estimation des coûts (us-east-1, à la demande, approximatif)

| Ressource | Coût mensuel estimé |
|---|---|
| 2 × EC2 `t2.micro` | ~17 $ |
| RDS `db.t3.micro` + 20 Go gp2 | ~15 $ |
| 2 IPv4 publiques | ~7 $ |
| Secrets Manager (1 secret) | ~0,40 $ |
| **Total** | **~40 $ / mois** |

Après la migration, l'EC2 de la phase 1 peut être supprimée (−8 $ et −1 IPv4).

---

## Dépannage

| Symptôme | Cause / solution |
|---|---|
| `voc-cancel-cred`, `ExpiredToken` | Le labo a été redémarré : mettre à jour `.env`, `~/.aws/credentials` **et** les variables HCP |
| `Can't connect to local MySQL server` | Tu es sur l'EC2 app (pas de MySQL) : connecte-toi à `university-poc-web-server` |
| La page « Students » est en erreur sur `app_url` | Dans l'ordre : migration pas faite (table absente), puis secret non lu (`Secrets not found` dans le log), puis règle de SG |
| `InvalidParameterValue` sur un security group | Pas d'accents ni d'apostrophes dans les `description` |
| `secret ... scheduled for deletion` | `aws secretsmanager delete-secret --secret-id Mydbsecret --force-delete-without-recovery` |
| Aucune instance visible dans la console | Vérifier la région en haut à droite : **N. Virginia (us-east-1)** |

---

## Nettoyage

```bash
terraform destroy
```

---

## Sécurité du dépôt

- **Ne jamais committer** `.env`, `*.tfstate` ou `*.pem` (déjà listés dans `.gitignore`).
- Le state contient le mot de passe de la base. Il est stocké chiffré dans HCP Terraform.
- `.terraformignore` empêche l'envoi de `.env` et du state local vers HCP Terraform lors des runs distants.

## Limites connues et pistes d'amélioration

- RDS mono-AZ sans sauvegarde : en production, il faudrait `multi_az = true`, `backup_retention_period ≥ 7` et `deletion_protection = true`.
- SSH ouvert à `0.0.0.0/0` : à restreindre via la variable `admin_cidr`, ou à remplacer par SSM Session Manager.
- HTTP uniquement (pas de HTTPS ni d'authentification), comme le permet le sujet.
- Phase 3 : l'Application Load Balancer nécessitera un **deuxième subnet public** dans une autre AZ.
