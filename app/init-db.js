// Cree la table "students" si elle n'existe pas encore, AVANT de demarrer l'application.
//
// Pourquoi : l'application (code fourni par AWS, non modifie) ne cree pas sa table.
// Sur une base RDS neuve (nouveau labo, ou apres un "terraform destroy"), la page
// "Students" serait en erreur. Ce script est lance par le Dockerfile :
//   node init-db.js && node index.js
//
// Memes parametres de connexion que l'application (app/app/config/config.js) :
//   - sur AWS : le secret "Mydbsecret" (Secrets Manager, us-east-1) ;
//   - sinon (test local, pipeline CI) : les valeurs par defaut de l'app (MySQL du docker compose).
// La requete SQL vient de init.sql. "CREATE TABLE IF NOT EXISTS" ne change rien
// si la table existe deja : les donnees ne sont jamais effacees.

const fs = require("fs");
const path = require("path");
const AWS = require("aws-sdk");
const mysql = require("mysql2/promise");

const PAR_DEFAUT = { host: "localhost", user: "nodeapp", password: "student12", db: "STUDENTS" };
const ESSAIS = 30; // 30 essais...
const PAUSE_MS = 5000; // ...toutes les 5 s : la base a 2 min 30 pour repondre

async function lireParametres() {
  try {
    const client = new AWS.SecretsManager({ region: "us-east-1" });
    const data = await client.getSecretValue({ SecretId: "Mydbsecret" }).promise();
    console.log("[init-db] parametres de connexion lus dans le secret Mydbsecret");
    return JSON.parse(data.SecretString);
  } catch (err) {
    console.log("[init-db] secret Mydbsecret introuvable : base locale par defaut");
    return PAR_DEFAUT;
  }
}

async function main() {
  const p = await lireParametres();
  const sql = fs.readFileSync(path.join(__dirname, "init.sql"), "utf8");

  for (let essai = 1; essai <= ESSAIS; essai++) {
    try {
      const connexion = await mysql.createConnection({
        host: p.host,
        user: p.user,
        password: p.password,
        database: p.db,
      });
      await connexion.query(sql);
      await connexion.end();
      console.log("[init-db] table students prete");
      return;
    } catch (err) {
      // On n'affiche que le code d'erreur (jamais le mot de passe)
      console.log(`[init-db] base pas encore prete (essai ${essai}/${ESSAIS}) : ${err.code || "erreur"}`);
      await new Promise((attendre) => setTimeout(attendre, PAUSE_MS));
    }
  }

  // Le conteneur s'arrete ; avec "--restart always" (EC2), Docker le relance et on reessaie
  console.error("[init-db] echec : impossible de creer la table students");
  process.exit(1);
}

main();
