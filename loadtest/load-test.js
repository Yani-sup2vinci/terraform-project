// Phase 5 : test de charge lance par le pipeline CI/CD (job "load-test") contre l'ALB.
//
// Lancer a la main (Docker) :
//   docker run --rm -e BASE_URL=http://<dns de l'ALB> -v "$PWD/loadtest:/scripts" grafana/k6 run /scripts/load-test.js
//
// Pages testees : "/" et "/supplier-add", qui n'utilisent PAS la base de donnees.
// On ne vise volontairement pas "/students/" : l'application ouvre une connexion MySQL
// a chaque requete sans jamais la fermer (app/app/models/supplier.model.js). Sous charge,
// RDS atteindrait sa limite de connexions ("Too many connections") et l'app planterait.
// Le sujet interdit de modifier le code de l'app : on teste donc la couche web (ALB + instances).

import http from "k6/http";
import { check, sleep } from "k6";

const BASE_URL = __ENV.BASE_URL;
if (!BASE_URL) {
  throw new Error("Variable BASE_URL manquante (ex : -e BASE_URL=http://<dns de l'ALB>)");
}

export const options = {
  // Montee progressive a 50 utilisateurs virtuels, palier de 4 min, puis descente (~6 min)
  stages: [
    { duration: "1m", target: 50 },
    { duration: "4m", target: 50 },
    { duration: "1m", target: 0 },
  ],
  // Le job echoue si ces seuils ne sont pas respectes
  thresholds: {
    http_req_failed: ["rate<0.01"], // moins de 1 % d'erreurs
    http_req_duration: ["p(95)<2000"], // 95 % des reponses en moins de 2 s
  },
};

export default function () {
  const accueil = http.get(`${BASE_URL}/`);
  check(accueil, { "accueil : statut 200": (r) => r.status === 200 });

  const formulaire = http.get(`${BASE_URL}/supplier-add`);
  check(formulaire, { "formulaire : statut 200": (r) => r.status === 200 });

  sleep(0.1);
}
