# Schéma de la base de données 0.3

Ce document décrit le schéma 0.3 après séparation entre contenu de banque et
données utilisateur. La migration v3 produit exactement ce schéma (le fichier
SQL associé) ; un test compare les deux. Les tables 0.2 sont renommées avec le
préfixe `legacy_` lorsqu'elles contiennent des données d'apprenant, le temps que
la migration de contenu les rattache à la banque (voir plus bas), puis
supprimées. Les tables de banque sont créées sans les validations métier, qui
restent en Dart.

## Principes retenus

- `bank_commit.uid` est l'identité portable d'un état de banque. Il n'existe pas
  de `bank_uid` distinct.
- Le commit racine d'une banque fournie par Psitta a un UID stable fourni par
  la banque ; il ne doit pas être généré indépendamment sur chaque appareil.
- `learning_bank.id` est un identifiant local à la base utilisateur. La table
  liste les banques installées et pointe vers leur commit courant.
- Les définitions d'exercices, les textes, les phrases, les langues, la
  description, les profils de session et les opérations sur les médias sont
  des changements de banque. Leur état courant est résolu depuis la chaîne de
  commits.
- Les identifiants d'entité sont dans `payload_json`. Le type d'entité et
  l'opération sont portés par `change_type` (par exemple `add exercise` ou
  `update session profile`) ; le payload contient l'identifiant entier local au type et au commit et l'état complet
  de l'entité. Un commit ne peut contenir qu'un changement par entité, sauf
  une suppression suivie d'un ajout (change_id croissant).
- `media` est un catalogue local des fichiers physiques. Le SHA-256 identifie
  le contenu binaire et permet de partager le même fichier entre exercices,
  commits et banques.
- En 0.3, le commit racine est assemblé après l'installation de tout le contenu
  livré, y compris les audios et leurs références HTML. L'ajout des audios au
  corpus initial ne crée donc pas de commit enfant séparé.
- La progression, le SRS, l'historique des réponses et les sessions sont des
  données utilisateur, séparées du contenu versionné.

## Tables de banques et de commits

### `learning_bank`

| Colonne | Rôle |
|---|---|
| `id INTEGER PRIMARY KEY` | Identifiant local de la banque installée |
| `head_commit_uid TEXT NOT NULL` | Commit qui définit l'état courant |

`head_commit_uid` référence `bank_commit(uid)`. Les métadonnées ne sont pas des colonnes de cette table : elles sont portées
par le changement initial `add learning bank`.

### `bank_commit`

| Colonne | Rôle |
|---|---|
| `uid TEXT PRIMARY KEY` | Identité portable du commit et de l'état qu'il représente |
| `parent_uid TEXT NULL` | Parent unique ; nul pour un commit racine |
| `is_frozen INTEGER NOT NULL` | `0` pour un brouillon modifiable, `1` pour un commit figé |
| `format_version INTEGER NOT NULL` | Version du format des changements de ce commit (1 pour le format initial) |

Un commit figé ne peut pas être modifié. Il reste supprimable lorsque la banque
et les commits qui en dépendent sont supprimés.

### `bank_change`

| Colonne | Rôle |
|---|---|
| `commit_uid TEXT NOT NULL` | Commit contenant ce changement |
| `change_id INTEGER NOT NULL` | Identifiant local au commit |
| `previous_commit_uid TEXT NULL` | Commit du changement précédent de la même entité |
| `previous_change_id INTEGER NULL` | Identifiant du changement précédent |
| `change_type TEXT NOT NULL` | Opération et type d'entité, par exemple `add exercise` |
| `payload_json TEXT NOT NULL` | Identifiant interne et état complet de l'entité |

Clé primaire : `(commit_uid, change_id)`. `change_id` est un entier local au
commit, attribuable par exemple par `MAX(change_id) + 1` dans une transaction.
La paire précédente est soit entièrement nulle, soit entièrement renseignée et
référence une ligne de `bank_change`. La validation que ce précédent appartient
à un ancêtre du commit et concerne la même entité est faite par le résolveur
applicatif.

Le type d'entité est implicite dans `change_type`, donc il n'est pas répété dans
le JSON. La liste des valeurs de `change_type` retenue pour la 0.3 est :

- `add learning bank`
- `add exercise`
- `add sentence group`
- `add sentence`
- `add content`
- `add media`
- `remove media`
- `add session profile`
- `update session profile`
- `add session profile list`
- `update session profile list`

Le premier changement du commit racine est exactement un `add learning bank`.
Son payload contient `source_language`, `target_language`, `name` (chaînes non
vides) et éventuellement `description` (chaîne). Il est unique dans la lignée
et non modifiable en 0.3. Les autres changements peuvent suivre dans le même
commit. Le format 1 est le seul format accepté en 0.3 ; chaque changement
hérite du `format_version` de son commit. Un profil de session et la liste des
profils sont deux types d'entité distincts (voir « Paramètres ») ; il n'y a pas
de suppression de profil en 0.3.

Chaque payload d'exercice, contenu, phrase ou groupe contient un identifiant
entier unique par type dans l'état de banque considéré, ainsi que son état
complet. Une correction conserve cet entier ; une suppression autorise sa
réattribution, y compris dans le même commit. Les références entre entités
utilisent les entiers et sont résolues dans l'état de banque considéré.
Les références éditoriales reconstruites en mémoire désignent les changements
exacts par `(commit_uid, change_id)`.
Le changement ne répète jamais sa propre clé primaire dans son payload.
Une mise à jour n'est pas un patch : elle sérialise toute la nouvelle entité.
Le changement précédent permet de retrouver l'état antérieur et de recalculer
un diff si nécessaire. Les identifiants locaux SQLite ne sont jamais
sérialisés comme identifiants de contenu.

Exemples indicatifs des payloads :

```json
{
  "exercise_id": 1,
  "exercise_type": "word",
  "content_id": 1,
  "priority_order": 10,
  "training_count_max": 0
}
```

Un exercice phrase référence un groupe ; le groupe porte l'ordre des phrases,
et chaque phrase référence son contenu séparément :

```json
{
  "exercise_id": 2,
  "exercise_type": "sentence",
  "sentence_group_id": 1,
  "priority_order": 10,
  "training_count_max": 3
}
```

```json
{
  "sentence_group_id": 1,
  "sentence_ids": [1, 2]
}
```

```json
{
  "sentence_id": 1,
  "content_id": 1
}
```

L'association entre les phrases et le groupe est portée par la liste ordonnée
`sentence_ids` du changement de groupe. Chaque ID numérique hérité de la base
0.2 est conservé comme entier ; les clés
numériques propres à SQLite (valeurs de `field_definition`, `field_value` et
`media`) ne sont jamais exportées.

Chaque champ de contenu embarque les métadonnées de définition nécessaires ;
il n'y a pas de changement indépendant de définition de champ. `value_type`,
`side` et `display_order` sont des valeurs sémantiques, pas des clés locales :

```json
{
  "content_id": 1,
  "fields": [
    {
      "value_type": "html",
      "side": "front",
      "display_order": 0,
      "text_value": "<p>日本語</p>"
    },
    {
      "value_type": "audio",
      "side": "front",
      "display_order": 1,
      "media_sha256": "…"
    }
  ]
}
```

Les métadonnées d'un média ajouté sont décrites par son changement, tandis que
les contenus d'exercices y font référence par SHA-256. Dans un champ HTML, la
référence est écrite dans `src` ou `poster` sous la forme `psitta://media/<sha256>` ;
le résolveur remplace cette URI par le chemin local à l'affichage. Les HTML et
les changements `add media` sont tous inclus dans le commit racine assemblé
après l'installation du corpus 0.3. Un profil de session et la liste des
profils ont chacun leur changement :

```json
{
  "sha256": "…",
  "mime_type": "audio/ogg",
  "size": 12345,
  "filename": "example.ogg"
}
```

```json
{
  "profile_id": "custom",
  "title": "Custom",
  "values": {
    "new_counts": {"character": 7, "word": 3, "sentence": 0},
    "max_review_count": -1,
    "hidden_exercise_types": []
  }
}
```

```json
{
  "profile_ids": ["kana_learning", "first_sentences", "advanced_learning", "custom"],
  "active_profile_id": "kana_learning"
}
```

`priority_order` est un entier non unique dans le JSON de chaque exercice. Les égalités sont autorisées ; l'entier `exercise_id` départage les exercices de même priorité dans un commit. L'ordre exact et sa sémantique pour la sélection des sessions doivent rester cohérents avec le planificateur. Les changements de
phrase, groupe, contenu et média restent des entités distinctes : chaque
changement ne décrit qu'une entité.

La règle « au plus un changement par entité et par commit, sauf suppression
puis ajout », la forme JSON du
payload, la cohérence de la paire de références précédente, l'absence de
référence à soi-même et la validité du type d'opération sont contrôlées dans le
domaine ou la couche applicative, avec des tests dédiés. Les FK SQL ne
garantissent que l'existence des commits et changements référencés ; le
résolveur vérifie que le changement précédent concerne la même entité et que
son commit est un ancêtre.

Le schéma ne peut pas garantir qu'un `learning_bank.head_commit_uid` est
atteignable depuis un parent racine valide, que les langues racines sont
présentes et immuables, ni qu'un snapshot de session appartient à la lignée de
sa banque : ces invariants nécessitent le service de banque. Une banque est
identifiée par son commit racine et ses descendants ; il n'existe ni UID de
banque distinct, ni table de merge ou de parent multiple.

## Catalogue de fichiers média

La table `media` reste une table locale de stockage, avec une ligne par contenu
binaire distinct. Le fichier lui-même est toujours lu dans le dossier de
médias de l'application, sous le nom `<sha256>.<ext>` ; un média livré y est
copié depuis son asset lors de sa première lecture.

| Colonne | Rôle |
|---|---|
| `id INTEGER PRIMARY KEY` | Clé locale utilisée par le stockage |
| `path TEXT NOT NULL` | Source du fichier : `asset://<chemin>` pour un média livré avec l'application |
| `mime_type TEXT NOT NULL` | Type du fichier |
| `size INTEGER NOT NULL` | Taille en octets |
| `sha256 TEXT NOT NULL UNIQUE` | Identité du contenu binaire |

Les changements de banque ajoutent ou retirent une référence de média par son
SHA-256. Ils peuvent porter les métadonnées éditoriales propres à la banque.
Retirer un média de l'état courant ne supprime pas son fichier tant qu'un
historique conservé le référence. La vérification de collecte physique peut
être optimisée ultérieurement. Les payloads des changements médias et des
exercices peuvent répéter le SHA-256 : c'est une duplication de métadonnées de
référence, pas une duplication des octets du fichier.

Les DAO d'insertion devront rechercher/réutiliser la ligne existante par SHA-256
avant d'insérer. L'index unique seul ne réalise pas cette déduplication.

## Progression utilisateur

### `exercise_progress`

| Colonne | Rôle |
|---|---|
| `id INTEGER PRIMARY KEY` | Clé locale courte utilisée par les FK des données de progression |
| `learning_bank_id INTEGER NOT NULL` | Banque locale à laquelle appartient cette progression |
| `active_commit_uid TEXT NOT NULL` | Commit contenant la définition actuellement suivie |
| `active_change_id INTEGER NOT NULL` | Changement définissant actuellement l'exercice |

Contrainte unique : `(learning_bank_id, active_commit_uid, active_change_id)`.
La paire active référence `bank_change(commit_uid, change_id)`. L'identifiant
numérique de l'exercice se trouve dans le payload ; il n'est pas dupliqué.
Le résolveur vérifie le type du changement et son appartenance à la banque. Cette ligne est
conservée lorsque la définition change ; ses pointeurs vers le changement
actif sont mis à jour afin de préserver la progression. Une suppression
d'exercice n'efface donc pas automatiquement sa progression ni son historique.

### `srs_state`

| Colonne | Rôle |
|---|---|
| `exercise_progress_id INTEGER PRIMARY KEY` | Progression concernée et FK vers `exercise_progress(id)` |
| `state INTEGER NOT NULL` | État FSRS |
| `step INTEGER NULL` | Étape d'apprentissage/réapprentissage |
| `stability REAL NULL` | Stabilité FSRS |
| `difficulty REAL NULL` | Difficulté FSRS |
| `due INTEGER NOT NULL` | Échéance |
| `last_review INTEGER NULL` | Date de la dernière révision |

### `exercise_history`

| Colonne | Rôle |
|---|---|
| `id INTEGER PRIMARY KEY` | Identifiant local de l'événement |
| `exercise_progress_id INTEGER NOT NULL` | Progression concernée |
| `sentence_commit_uid TEXT NULL` | Commit du changement exact de la phrase présentée |
| `sentence_change_id INTEGER NULL` | Changement exact de la phrase présentée |
| `grade INTEGER NOT NULL` | Note FSRS enregistrée |
| `answered_at TEXT NOT NULL` | Date de réponse |
| `status INTEGER NOT NULL` | Statut de l'exercice au moment de la réponse |

FK vers `exercise_progress(id)` en cascade. Dans le schéma final, la paire
nullable de phrase référence `bank_change(commit_uid, change_id)` ; sa
cohérence (deux valeurs présentes ou deux nulles) est validée en Dart.

### `sentence_instance_progress`

Cette table remplace `sentence_state`, qui mélangeait l'identifiant du contenu
et sa progression utilisateur :

| Colonne | Rôle |
|---|---|
| `exercise_progress_id INTEGER NOT NULL` | Progression de l'exercice phrase |
| `sentence_id INTEGER NOT NULL` | Identifiant numérique de la phrase dans le payload |
| `shown_count INTEGER NOT NULL` | Nombre d'affichages |
| `accumulated_score REAL NOT NULL` | Score de sélection accumulé |
| `is_in_learning INTEGER NOT NULL` | État d'apprentissage de cette phrase |

Clé primaire : `(exercise_progress_id, sentence_id)`. Lors de l'activation
future d'un commit, une correction conserve l'état de phrase ; une suppression
retire cet état avant un éventuel ajout utilisant le même identifiant.

## Sessions

### `session_result`

| Colonne | Rôle |
|---|---|
| `id INTEGER PRIMARY KEY` | Identifiant local du résultat/session |
| `session_type_index INTEGER NOT NULL` | Type de session |
| `number_unique_exercises_completed INTEGER NOT NULL` | Nombre d'exercices terminés |
| `total_time_spent_microseconds INTEGER NOT NULL DEFAULT 0 CHECK (… >= 0)` | Durée cumulée, ≥ 0 |
| `started_at TEXT NULL` | Date de début |
| `end_at TEXT NULL` | Date de fin ; nulle si active |
| `learning_bank_id INTEGER NOT NULL` | Banque locale de la session |
| `bank_commit_uid TEXT NOT NULL` | État précis de la banque utilisé au démarrage |

Le commit est enregistré comme instantané de la session : le pointeur de la
banque peut avancer après la session. `bank_commit_uid` référence
`bank_commit(uid)`, et `learning_bank_id` référence l'installation locale. Ces
deux FKs garantissent uniquement que la banque installée et le commit existent,
pas que le commit appartient à sa lignée ; cette vérification est applicative.
En 0.3, une session reste valide tant que son commit appartient à la lignée de
la tête : seuls les profils changent après la racine, donc ses exercices restent
actifs quand un réglage crée ou modifie le brouillon.
La suppression d'une installation supprime ses résultats et sessions en cours
par cascade. Un commit ne peut être supprimé que s'il n'est référencé ni comme
parent, ni par un pointeur de banque, ni par un résultat de session. Ses
changements sont supprimés avec lui ; l'immutabilité interdit de les modifier
tant que le commit existe.

### `active_session_exercise`

| Colonne | Rôle |
|---|---|
| `session_result_id INTEGER NOT NULL` | Session parente |
| `exercise_progress_id INTEGER NOT NULL` | Progression de l'exercice |
| `status_index INTEGER NOT NULL` | Statut d'avancement dans la session |
| `training_count INTEGER NULL` | Nombre restant pour l'entraînement de phrase |

Clé primaire `(session_result_id, exercise_progress_id)`. FKs vers
`session_result(id)` et `exercise_progress(id)`, en cascade.

`session_result_status_count` conserve les colonnes `id_session_result INTEGER
NOT NULL`, `status_index INTEGER NOT NULL` et
`number_exercise_completed INTEGER NOT NULL`, la clé primaire
`(id_session_result, status_index)` et la FK cascade vers `session_result(id)`.

Pour `exercise_progress`, `srs_state`, `exercise_history` et
`sentence_instance_progress`, la suppression de la progression supprime les
données utilisateur dépendantes. La suppression d'une session supprime son
instantané d'exercices et ses compteurs, sans supprimer la progression elle-
même.

## Paramètres

`app_setting(key, value)` stocke les paramètres globaux de l'application : le
thème (`appearance.theme`), l'heure de début de la journée d'apprentissage
(`learning.day_start`, `"HH:MM"`, 04:00 par défaut, appliquée à la série et aux
statistiques du jour) et l'état de la série quotidienne.

Les paramètres d'une banque sont des profils de session, stockés comme
changements de banque :

- une entité `session profile` par profil, identifiée par `profile_id`, stable
  dans la banque. Le titre est affiché et ne sert pas d'identité. `values`
  contient les nouveaux exercices par type, le maximum de révisions (-1 : sans
  limite, au plus 999 999) et les types d'exercice dont les sessions sont
  masquées. Une valeur absente prend la valeur par défaut du code, qui est celle
  du profil « Kana learning » ; l'application écrit toujours toutes les valeurs ;
- une entité unique `session profile list`, qui donne l'ordre d'affichage
  (`profile_ids`) et le profil actif (`active_profile_id`). Les identifiants
  sont distincts, le profil actif fait partie de la liste, et chaque identifiant
  doit désigner un profil existant à la fin de chaque commit.

La banque officielle fournit quatre profils : `kana_learning`,
`first_sentences`, `advanced_learning` et `custom`. En 0.3, seul `custom` est
modifiable ; c'est une règle de l'application, pas une donnée du profil.

La première modification (choix du profil ou valeur de `custom`) crée un commit
enfant non figé de la tête et y déplace la tête. Les modifications suivantes
remplacent le changement de la même entité dans ce brouillon. La restauration de
`custom` supprime son changement du brouillon ; le profil actif est conservé. Le
brouillon n'est jamais supprimé, car des sessions peuvent le référencer.

## Tables 0.2 supprimées

Ces tables n'existent plus en 0.3 ; leur contenu est représenté par les
changements de banque :

- `exercise`, `word_exercise`, `sentence_exercise`, `character_exercise` ;
- `content`, `field_definition`, `field_value` ;
- `sentence_group`, `sentence_instance`.

`sentence_state` est remplacée par `sentence_instance_progress`. `srs_state`,
`exercise_history`, `active_session_exercise` et `session_result` sont
conservées avec les nouvelles références décrites plus haut.

## Migration du corpus v0.3

La migration v3 (SQL) renomme les tables 0.2 en `legacy_*` et crée le schéma
0.3. `ReleaseContentMigration` s'exécute ensuite, car elle a besoin du corpus
livré. En une seule transaction, elle :

1. lit les données d'apprenant legacy et associe chaque ancien exercice au
   nouveau, par type et par rang dans l'ordre des identifiants legacy (l'ordre
   source de tous les importeurs précédents) ; chaque association est confirmée
   en comparant le HTML de la face avant, inchangé en 0.3 (l'audio est au dos) ;
   les phrases sont associées par rang d'instance dans leur groupe ;
2. supprime les tables `legacy_*`, ancien corpus compris ;
3. installe le corpus 0.3 comme commit racine figé, avec le catalogue média et
   une progression neuve pour chaque exercice ;
4. rattache les états FSRS, la progression par phrase, l'historique (mêmes
   identifiants), les résultats de session et les sessions à reprendre ;
5. reporte les réglages de session 0.1/0.2 dans le profil `custom` d'un
   brouillon et l'active. Les valeurs jamais enregistrées prennent les valeurs
   par défaut de la 0.2 (4 mots, 3 phrases, 5 kana, révisions sans limite), afin
   que les sessions restent identiques après la mise à jour. Les clés
   `sessions.*` sont ensuite retirées de `app_setting`.

Un type d'exercice absent de l'ancienne base (les kana pour un utilisateur
passé directement de 0.1 à 0.3) démarre avec une progression neuve. Tout autre
écart (effectif ou HTML différent) lève une erreur : la transaction est annulée,
les tables `legacy_*` restent intactes et la migration est retentée au prochain
lancement. Le thème et la série quotidienne restent dans `app_setting`.

Une sauvegarde de schéma antérieur passe par les mêmes migrations et par
`ReleaseContentMigration` dans sa copie temporaire, avant d'être comparée à la
base active puis restaurée. Le snapshot livré aux nouvelles installations
contient déjà le corpus 0.3 et son commit racine.

## Décisions de format validées pour la 0.3

- `format_version = 1` dans `bank_commit` versionne le format des payloads, indépendamment de l'UID du commit. Un lecteur refuse un format inconnu plutôt que de l'interpréter approximativement.
- Les changements contiennent des snapshots complets de chaque entité modifiée, et non des patches ; une entité inchangée n'est pas répétée.
- `add exercise` contient `priority_order` (entier non unique). Pour le corpus officiel, il suit l'ordre source des exercices.
- `add media` contient au minimum `sha256`, `filename`, `mime_type`, `size`. Le nom est une métadonnée éditoriale et non une identité physique.
- Les références HTML de médias utilisent `psitta://media/<sha256>` et sont résolues localement.
- `add/update session profile` contient `profile_id`, `title` et `values` ; `add/update session profile list` contient `profile_ids` et `active_profile_id`.
- Les métadonnées additionnelles de licence et les dépendances pédagogiques sont reportées à une évolution du format ; elles ne font pas partie de la 0.3.
- Les mises à jour futures conservent la progression lorsque l'identité de l'exercice est préservée ; un exercice supprimé puis recréé reçoit une nouvelle progression, même si son identifiant numérique est réutilisé. Les commits téléchargés peuvent rester inactifs.

## Conversion du corpus officiel

`ReleaseBankRoot.fromCorpus` construit le commit racine directement depuis les
fichiers JSONL livrés, sans passer par la base. Il ajoute les langues
(`source_language`, `target_language`), le nom, la description, puis les quatre
profils de session et leur liste, dans cet ordre. Il ne lit ni `app_setting` ni la progression.

Les identifiants d'entités suivent l'ordre source (mots, puis groupes de
phrases, puis kana). L'UID du commit est le SHA-256 des changements ordonnés :
chaque appareil obtient le même UID pour le même corpus (audios inclus), et un
test vérifie qu'il correspond à celui du snapshot livré.

## Identifiants typés du domaine

Les identifiants locaux de progression, banque, session, historique et média
sont des entiers positifs typés. Les références éditoriales ExerciseId,
ContentId, SentenceId et SentenceGroupId désignent un changement exact par
(CommitUid, change_id), où change_id est non négatif. Une correction change
la référence éditoriale mais ne change pas l'identité locale de progression.
Les types distincts ne sont jamais égaux, même si leurs valeurs coïncident.
Les identifiants internes aux payloads sont des entiers, notamment pour
le départage de priority_order par exercise_id. Ils ne sont pas les références
éditoriales du domaine. Les clés locales de progression ne sont pas des
identifiants portables d'échange.
