-- ============================================================================
-- La Grande Consultation de la Jeunesse — DuckDB schema, catalog & views
-- ============================================================================
-- Source of truth for the database schema, reference data and aggregation
-- macros. Built by backend/database/db_init.py:
--
--   cd backend
--   uv run python database/db_init.py                    # encrypted if a key is set
--   uv run python database/db_init.py --allow-plaintext   # force plaintext
--
-- The script is self-contained so it works in Docker.
--
-- Encryption at rest: DuckDB supports encrypted database files via a key
-- supplied at ATTACH time. This is encryption at rest, not end-to-end
-- encryption. The key is optional at build time; teams must supply
-- DB_ENCRYPTION_KEY for encrypted builds and deployments.
-- ============================================================================

CREATE TYPE question_type AS ENUM (
    'single_choice', 'multiple_choice', 'qualitative_scale', 'ranking',
    'boolean', 'number', 'matrix', 'free_text'
);

-- ---------------------------------------------------------------------------
-- Metadata and dimensions
-- ---------------------------------------------------------------------------
CREATE TABLE schema_version (
    version            INTEGER NOT NULL,
    built_at           TIMESTAMP NOT NULL,
    source_description VARCHAR NOT NULL
);
CREATE TABLE app_setting (
    key   VARCHAR PRIMARY KEY,
    value VARCHAR NOT NULL
);
CREATE TABLE dim_age_bracket (
    age_bracket_id SMALLINT PRIMARY KEY,
    min_age        SMALLINT NOT NULL,
    max_age        SMALLINT NOT NULL,
    label          VARCHAR NOT NULL,
    display_order  SMALLINT NOT NULL,
    CHECK (min_age <= max_age)
);
CREATE TABLE dim_department (
    department_code VARCHAR PRIMARY KEY,
    department_name VARCHAR NOT NULL,
    region_name     VARCHAR NOT NULL,
    display_order   SMALLINT NOT NULL
);
CREATE TABLE dim_education_level (
    education_level_code VARCHAR PRIMARY KEY,
    label                VARCHAR NOT NULL,
    display_order        SMALLINT NOT NULL
);
CREATE TABLE dim_gender (
    code          VARCHAR PRIMARY KEY,
    label         VARCHAR NOT NULL,
    display_order SMALLINT NOT NULL
);
CREATE TABLE dim_study_domain (
    code          VARCHAR PRIMARY KEY,
    label         VARCHAR NOT NULL,
    display_order SMALLINT NOT NULL
);
CREATE TABLE dim_housing (
    code          VARCHAR PRIMARY KEY,
    label         VARCHAR NOT NULL,
    display_order SMALLINT NOT NULL
);
CREATE TABLE dim_income_bracket (
    code          VARCHAR PRIMARY KEY,
    label         VARCHAR NOT NULL,
    display_order SMALLINT NOT NULL
);

-- ---------------------------------------------------------------------------
-- Question catalog
-- ---------------------------------------------------------------------------
CREATE TABLE question (
    question_id        INTEGER PRIMARY KEY,
    question_key       VARCHAR NOT NULL UNIQUE,
    parent_question_id INTEGER,
    question_number    SMALLINT,
    axis               VARCHAR NOT NULL,
    question_text      VARCHAR NOT NULL,
    question_type      question_type NOT NULL,
    max_selections     SMALLINT,
    matrix_orientation VARCHAR,
    min_value          DOUBLE,
    max_value          DOUBLE,
    is_optional        BOOLEAN NOT NULL DEFAULT FALSE,
    is_demographic     BOOLEAN NOT NULL DEFAULT FALSE,
    filter_key         VARCHAR,
    condition_json     JSON,
    display_order      SMALLINT NOT NULL,
    CHECK (matrix_orientation IS NULL OR matrix_orientation IN ('row_items', 'column_items')),
    CHECK (min_value IS NULL OR max_value IS NULL OR min_value <= max_value)
);
CREATE TABLE question_option (
    option_id     INTEGER PRIMARY KEY,
    question_id   INTEGER NOT NULL,
    group_code    VARCHAR NOT NULL DEFAULT 'main',
    option_code   VARCHAR NOT NULL,
    label         VARCHAR NOT NULL,
    display_order SMALLINT NOT NULL,
    numeric_value DOUBLE,
    is_exclusive  BOOLEAN NOT NULL DEFAULT FALSE,
    is_other      BOOLEAN NOT NULL DEFAULT FALSE,
    requires_text BOOLEAN NOT NULL DEFAULT FALSE,
    UNIQUE (question_id, group_code, option_code)
);

-- ---------------------------------------------------------------------------
-- Respondents and answer facts
-- ---------------------------------------------------------------------------
CREATE TABLE respondent (
    respondent_id              VARCHAR PRIMARY KEY,
    submission_id              VARCHAR NOT NULL UNIQUE,
    submitted_at               TIMESTAMP,
    age                        SMALLINT,
    age_bracket_id             SMALLINT,
    residence_department_code  VARCHAR,
    study_department_code      VARCHAR,
    establishment_label        VARCHAR,
    education_level_code       VARCHAR,
    gender_code                VARCHAR,
    study_domain_code          VARCHAR,
    housing_code               VARCHAR,
    income_bracket_code        VARCHAR,
    is_latest_submission       BOOLEAN NOT NULL DEFAULT TRUE,
    CHECK (age IS NULL OR (age >= 13 AND age <= 99))
);
CREATE TABLE fact_answer_choice (
    respondent_id VARCHAR NOT NULL,
    question_id   INTEGER NOT NULL,
    option_id     INTEGER NOT NULL,
    rank          SMALLINT,
    PRIMARY KEY (respondent_id, question_id, option_id),
    CHECK (rank IS NULL OR rank >= 1)
);
CREATE TABLE fact_answer_matrix (
    respondent_id    VARCHAR NOT NULL,
    question_id      INTEGER NOT NULL,
    row_option_id    INTEGER NOT NULL,
    column_option_id INTEGER NOT NULL,
    PRIMARY KEY (respondent_id, question_id, row_option_id, column_option_id)
);
CREATE TABLE fact_answer_number (
    respondent_id VARCHAR NOT NULL,
    question_id   INTEGER NOT NULL,
    value         DOUBLE NOT NULL,
    PRIMARY KEY (respondent_id, question_id)
);
CREATE TABLE fact_answer_boolean (
    respondent_id VARCHAR NOT NULL,
    question_id   INTEGER NOT NULL,
    value         BOOLEAN NOT NULL,
    PRIMARY KEY (respondent_id, question_id)
);
CREATE TABLE fact_answer_text (
    respondent_id VARCHAR NOT NULL,
    question_id   INTEGER NOT NULL,
    text          VARCHAR NOT NULL,
    PRIMARY KEY (respondent_id, question_id),
    CHECK (length(text) <= 500)
);
CREATE TABLE stopword_fr (
    word VARCHAR PRIMARY KEY
);

-- Documentation comments
COMMENT ON TABLE question IS 'Question catalog mapped to Swagger discriminators; ids 1-30 are top-level questions, >100 are conditional branches.';
COMMENT ON COLUMN question.condition_json IS 'JSON branch condition referencing parent question option codes or boolean value.';
COMMENT ON COLUMN question_option.numeric_value IS 'Ordinal score used for qualitative_scale and matrix scales; non-substantive labels such as Sans avis use 0 and remain included in stats.';
COMMENT ON TABLE respondent IS 'Deduplicated respondent projection for fast demographic filtering. Department filter targets residence_department_code.';
COMMENT ON TABLE fact_answer_choice IS 'Choices for single_choice, multiple_choice, ranking and qualitative_scale; rank is set for ranking answers.';
COMMENT ON TABLE fact_answer_matrix IS 'Matrix cells; orientation comes from question.matrix_orientation (row_items or column_items).';
COMMENT ON TABLE fact_answer_text IS 'Free text answers (Q30, max 500 chars); never exposed raw by public aggregates.';

-- ---------------------------------------------------------------------------
-- Reference data
-- ---------------------------------------------------------------------------
INSERT INTO schema_version VALUES (1, CURRENT_TIMESTAMP, 'Questionnaire CNE 2026 - D4g.xlsx (30 questions)');
INSERT INTO app_setting VALUES ('anonymity_threshold', '10');

INSERT INTO dim_age_bracket VALUES
    (1, 13, 17, '13-17 ans', 1),
    (2, 18, 20, '18-20 ans', 2),
    (3, 21, 24, '21-24 ans', 3),
    (4, 25, 29, '25-29 ans', 4),
    (5, 30, 99, '30 ans et +', 5);

INSERT INTO dim_department VALUES
    ('1', 'Ain', 'Auvergne-Rhône-Alpes', 1),
    ('2', 'Aisne', 'Hauts-de-France', 2),
    ('3', 'Allier', 'Auvergne-Rhône-Alpes', 3),
    ('4', 'Alpes-de-Haute-Provence', 'Provence-Alpes-Côte d''Azur', 4),
    ('5', 'Hautes-Alpes', 'Provence-Alpes-Côte d''Azur', 5),
    ('6', 'Alpes-Maritimes', 'Provence-Alpes-Côte d''Azur', 6),
    ('7', 'Ardèche', 'Auvergne-Rhône-Alpes', 7),
    ('8', 'Ardennes', 'Grand Est', 8),
    ('9', 'Ariège', 'Occitanie', 9),
    ('10', 'Aube', 'Grand Est', 10),
    ('11', 'Aude', 'Occitanie', 11),
    ('12', 'Aveyron', 'Occitanie', 12),
    ('13', 'Bouches-du-Rhône', 'Provence-Alpes-Côte d''Azur', 13),
    ('14', 'Calvados', 'Normandie', 14),
    ('15', 'Cantal', 'Auvergne-Rhône-Alpes', 15),
    ('16', 'Charente', 'Nouvelle-Aquitaine', 16),
    ('17', 'Charente-Maritime', 'Nouvelle-Aquitaine', 17),
    ('18', 'Cher', 'Centre-Val de Loire', 18),
    ('19', 'Corrèze', 'Nouvelle-Aquitaine', 19),
    ('2A', 'Corse-du-Sud', 'Corse', 20),
    ('2B', 'Haute-Corse', 'Corse', 21),
    ('21', 'Côte-d''Or', 'Bourgogne-Franche-Comté', 22),
    ('22', 'Côtes-d''Armor', 'Bretagne', 23),
    ('23', 'Creuse', 'Nouvelle-Aquitaine', 24),
    ('24', 'Dordogne', 'Nouvelle-Aquitaine', 25),
    ('25', 'Doubs', 'Bourgogne-Franche-Comté', 26),
    ('26', 'Drôme', 'Auvergne-Rhône-Alpes', 27),
    ('27', 'Eure', 'Normandie', 28),
    ('28', 'Eure-et-Loir', 'Centre-Val de Loire', 29),
    ('29', 'Finistère', 'Bretagne', 30),
    ('30', 'Gard', 'Occitanie', 31),
    ('31', 'Haute-Garonne', 'Occitanie', 32),
    ('32', 'Gers', 'Occitanie', 33),
    ('33', 'Gironde', 'Nouvelle-Aquitaine', 34),
    ('34', 'Hérault', 'Occitanie', 35),
    ('35', 'Ille-et-Vilaine', 'Bretagne', 36),
    ('36', 'Indre', 'Centre-Val de Loire', 37),
    ('37', 'Indre-et-Loire', 'Centre-Val de Loire', 38),
    ('38', 'Isère', 'Auvergne-Rhône-Alpes', 39),
    ('39', 'Jura', 'Bourgogne-Franche-Comté', 40),
    ('40', 'Landes', 'Nouvelle-Aquitaine', 41),
    ('41', 'Loir-et-Cher', 'Centre-Val de Loire', 42),
    ('42', 'Loire', 'Auvergne-Rhône-Alpes', 43),
    ('43', 'Haute-Loire', 'Auvergne-Rhône-Alpes', 44),
    ('44', 'Loire-Atlantique', 'Pays de la Loire', 45),
    ('45', 'Loiret', 'Centre-Val de Loire', 46),
    ('46', 'Lot', 'Occitanie', 47),
    ('47', 'Lot-et-Garonne', 'Nouvelle-Aquitaine', 48),
    ('48', 'Lozère', 'Occitanie', 49),
    ('49', 'Maine-et-Loire', 'Pays de la Loire', 50),
    ('50', 'Manche', 'Normandie', 51),
    ('51', 'Marne', 'Grand Est', 52),
    ('52', 'Haute-Marne', 'Grand Est', 53),
    ('53', 'Mayenne', 'Pays de la Loire', 54),
    ('54', 'Meurthe-et-Moselle', 'Grand Est', 55),
    ('55', 'Meuse', 'Grand Est', 56),
    ('56', 'Morbihan', 'Bretagne', 57),
    ('57', 'Moselle', 'Grand Est', 58),
    ('58', 'Nièvre', 'Bourgogne-Franche-Comté', 59),
    ('59', 'Nord', 'Hauts-de-France', 60),
    ('60', 'Oise', 'Hauts-de-France', 61),
    ('61', 'Orne', 'Normandie', 62),
    ('62', 'Pas-de-Calais', 'Hauts-de-France', 63),
    ('63', 'Puy-de-Dôme', 'Auvergne-Rhône-Alpes', 64),
    ('64', 'Pyrénées-Atlantiques', 'Nouvelle-Aquitaine', 65),
    ('65', 'Hautes-Pyrénées', 'Occitanie', 66),
    ('66', 'Pyrénées-Orientales', 'Occitanie', 67),
    ('67', 'Bas-Rhin', 'Grand Est', 68),
    ('68', 'Haut-Rhin', 'Grand Est', 69),
    ('69', 'Rhône', 'Auvergne-Rhône-Alpes', 70),
    ('70', 'Haute-Saône', 'Bourgogne-Franche-Comté', 71),
    ('71', 'Saône-et-Loire', 'Bourgogne-Franche-Comté', 72),
    ('72', 'Sarthe', 'Pays de la Loire', 73),
    ('73', 'Savoie', 'Auvergne-Rhône-Alpes', 74),
    ('74', 'Haute-Savoie', 'Auvergne-Rhône-Alpes', 75),
    ('75', 'Paris', 'Île-de-France', 76),
    ('76', 'Seine-Maritime', 'Normandie', 77),
    ('77', 'Seine-et-Marne', 'Île-de-France', 78),
    ('78', 'Yvelines', 'Île-de-France', 79),
    ('79', 'Deux-Sèvres', 'Nouvelle-Aquitaine', 80),
    ('80', 'Somme', 'Hauts-de-France', 81),
    ('81', 'Tarn', 'Occitanie', 82),
    ('82', 'Tarn-et-Garonne', 'Occitanie', 83),
    ('83', 'Var', 'Provence-Alpes-Côte d''Azur', 84),
    ('84', 'Vaucluse', 'Provence-Alpes-Côte d''Azur', 85),
    ('85', 'Vendée', 'Pays de la Loire', 86),
    ('86', 'Vienne', 'Nouvelle-Aquitaine', 87),
    ('87', 'Haute-Vienne', 'Nouvelle-Aquitaine', 88),
    ('88', 'Vosges', 'Grand Est', 89),
    ('89', 'Yonne', 'Bourgogne-Franche-Comté', 90),
    ('90', 'Territoire de Belfort', 'Bourgogne-Franche-Comté', 91),
    ('91', 'Essonne', 'Île-de-France', 92),
    ('92', 'Hauts-de-Seine', 'Île-de-France', 93),
    ('93', 'Seine-Saint-Denis', 'Île-de-France', 94),
    ('94', 'Val-de-Marne', 'Île-de-France', 95),
    ('95', 'Val-d''Oise', 'Île-de-France', 96),
    ('971', 'Guadeloupe', 'Guadeloupe', 97),
    ('972', 'Martinique', 'Martinique', 98),
    ('973', 'Guyane', 'Guyane', 99),
    ('974', 'La Réunion', 'La Réunion', 100),
    ('976', 'Mayotte', 'Mayotte', 101);

INSERT INTO dim_education_level VALUES
    ('bac+2', 'BTS, BUT, DUT, DEUST ou CPGE', 1),
    ('bac+3', 'Licence, Bachelor ou équivalent (Bac+3)', 2),
    ('master', 'Master, DEA, DESS, diplôme d''ingénieur ou équivalent (Bac+4/+5)', 3),
    ('doctorat', 'Doctorat (Bac+6 et +)', 4);

INSERT INTO dim_gender VALUES
    ('femme', 'Femme', 1),
    ('homme', 'Homme', 2),
    ('non_binaire', 'Non-binaire', 3),
    ('prefere_ne_pas_repondre', 'Je préfère ne pas répondre', 4);

INSERT INTO dim_study_domain VALUES
    ('agronomie', 'Agronomie', 1),
    ('art_design_architecture', 'Art, design, architecture', 2),
    ('audiovisuel_journalisme_medias', 'Audiovisuel, journalisme et médias', 3),
    ('communication_marketing', 'Communication et marketing', 4),
    ('commerce', 'Commerce', 5),
    ('droit_sciences_politiques', 'Droit et sciences politiques', 6),
    ('economie_gestion', 'Economie et gestion', 7),
    ('histoire_geographie_civilisation_archeologie', 'Histoire, géographie, civilisation et archéologie', 8),
    ('hotellerie_tourisme_services', 'Hôtellerie, tourisme et services', 9),
    ('ingenierie', 'Ingénierie (toutes spécialités)', 10),
    ('langues_litterature', 'Langues et littérature', 11),
    ('sante', 'Santé', 12),
    ('sciences_education_travail_social', 'Sciences de l''éducation, travail social', 13),
    ('sciences_environnement_ecologie', 'Sciences de l''environnement et écologie', 14),
    ('sciences_technologies', 'Sciences et technologies', 15),
    ('sciences_humaines_sociales', 'Sciences humaines et sociales (philosophie, sociologie, psychologie)', 16),
    ('sport', 'Sport', 17),
    ('autre', 'Autre', 18);

INSERT INTO dim_housing VALUES
    ('chez_parents_proches', 'Chez mes parents ou proches (pas de loyer à payer)', 1),
    ('logement_independant_location', 'En logement indépendant – location', 2),
    ('logement_independant_propriete', 'En logement indépendant – propriété ou mis à disposition (pas de loyer à payer)', 3),
    ('residence_universitaire_crous', 'En résidence universitaire CROUS', 4),
    ('residence_universitaire_privee', 'En résidence universitaire privée', 5),
    ('logement_etablissement', 'En logement mis à disposition par mon établissement (ex : INSA)', 6),
    ('pas_de_logement_stable', 'Je n''ai pas de logement stable', 7);

INSERT INTO dim_income_bracket VALUES
    ('moins_300', 'Moins de 300 €', 1),
    ('300_600', 'Entre 300 et 600 €', 2),
    ('600_900', 'Entre 600 et 900 €', 3),
    ('900_1200', 'Entre 900 et 1 200 €', 4),
    ('plus_1200', 'Plus de 1 200 €', 5),
    ('prefere_ne_pas_repondre', 'Je préfère ne pas répondre', 6);

-- Questions: 30 top-level ids 1..30 + conditional branches 117, 901, 902, 1401, 1402
INSERT INTO question VALUES
    (1, 'Q1', NULL, 1, 'Profil', 'Es-tu étudiant·e cette année ?', 'single_choice'::question_type, NULL, NULL, NULL, NULL, FALSE, TRUE, NULL, NULL, 1),
    (2, 'Q2', NULL, 2, 'Profil', 'Quel est ton genre ?', 'single_choice'::question_type, NULL, NULL, NULL, NULL, FALSE, TRUE, NULL, NULL, 2),
    (3, 'Q3', NULL, 3, 'Profil', 'Quel âge as-tu ?', 'number'::question_type, NULL, NULL, 13, 99, FALSE, TRUE, 'age_bracket', NULL, 3),
    (4, 'Q4', NULL, 4, 'Mode de vie et consommation', 'Comment te déplaces-tu principalement au quotidien ? Merci de sélectionner entre 1 à 3 réponses dans l''ordre, de la mobilité la plus utilisée à la moins utilisée.', 'ranking'::question_type, 3, NULL, NULL, NULL, FALSE, FALSE, NULL, NULL, 4),
    (5, 'Q5', NULL, 5, 'Mode de vie et consommation', 'Pour des raisons de budget limité, est-ce que certaines des situations suivantes te sont déjà arrivées : Une réponse par ligne', 'matrix'::question_type, NULL, 'row_items', NULL, NULL, FALSE, FALSE, NULL, NULL, 5),
    (6, 'Q6', NULL, 6, 'Mode de vie et consommation', 'Par ordre de priorités, quels sont tes critères d''alimentation (achat et cuisine) ? Merci de sélectionner entre 1 à 3 réponses dans l''ordre de tes priorités.', 'ranking'::question_type, 3, NULL, NULL, NULL, FALSE, FALSE, NULL, NULL, 6),
    (7, 'Q7', NULL, 7, 'Mode de vie et consommation', 'Depuis que tu es en études supérieures, as-tu changé tes habitudes alimentaires ? Réponse unique', 'single_choice'::question_type, NULL, NULL, NULL, NULL, FALSE, FALSE, NULL, NULL, 7),
    (8, 'Q8', 7, 8, 'Mode de vie et consommation', 'Si Q7. est "Non, mais mes habitudes avaient déjà changé avant mes études." OU "Oui, je les ai changées." (8.a) Pour quelles raisons tes habitudes alimentaires ont-elles changé? Si Q7. est "Non, mais j''aimerais les changer" (8.b) Pour quelles raisons souhaiterais-tu changer tes habitudes alimentaires ?', 'ranking'::question_type, 5, NULL, NULL, NULL, FALSE, FALSE, NULL, '{"question_id": 7, "option_codes": ["non_habitudes_changees_avant_etudes", "oui_je_les_ai_changees", "non_aimerais_les_changer"], "branches": {"8.a": ["non_habitudes_changees_avant_etudes", "oui_je_les_ai_changees"], "8.b": ["non_aimerais_les_changer"]}}'::JSON, 8),
    (9, 'Q9', NULL, 9, 'Engagement', 'Est-ce que tu t''engages en ce moment ? L''engagement peut prendre des formes très différentes : une participation ponctuelle, un investissement régulier dans une association, un engagement politique... Les exemples sont là pour t''aider, mais c''est toi qui décides ce que « s''engager » veut dire pour toi.', 'boolean'::question_type, NULL, NULL, NULL, NULL, FALSE, FALSE, NULL, NULL, 9),
    (901, 'Q9_YES', 9, 9, 'Engagement', 'De quelle manière t''engages-tu ? Réponse multiple', 'multiple_choice'::question_type, NULL, NULL, NULL, NULL, FALSE, FALSE, NULL, '{"question_id": 9, "value": true}'::JSON, 901),
    (902, 'Q9_NO', 9, 9, 'Engagement', 'Quelles sont les raisons qui t''empêchent de t''engager ? Réponse multiple', 'multiple_choice'::question_type, NULL, NULL, NULL, NULL, FALSE, FALSE, NULL, '{"question_id": 9, "value": false}'::JSON, 902),
    (10, 'Q10', NULL, 10, 'Engagement', 'En dehors des heures de cours, identifies-tu des contraintes qui freinent ton/tes engagement(s) ? Réponse multiple', 'multiple_choice'::question_type, NULL, NULL, NULL, NULL, FALSE, FALSE, NULL, '{"question_id": 9, "value": true}'::JSON, 10),
    (11, 'Q11', NULL, 11, 'Engagement', 'Comment te positionnes-tu par rapport à chacune de ces actions ? Une seule réponse par ligne', 'matrix'::question_type, NULL, 'column_items', NULL, NULL, FALSE, FALSE, NULL, NULL, 11),
    (12, 'Q12', NULL, 12, 'Engagement', 'Quel est ton rapport au vote ? Réponse unique', 'single_choice'::question_type, NULL, NULL, NULL, NULL, FALSE, FALSE, NULL, NULL, 12),
    (13, 'Q13', NULL, 13, 'Information/médias', 'À quel point l''actualité t''inquiète-t-elle dans les domaines suivants ? Une réponse par ligne', 'matrix'::question_type, NULL, 'row_items', NULL, NULL, FALSE, FALSE, NULL, NULL, 13),
    (14, 'Q14', NULL, 14, 'Information/médias', 'Utilises-tu de l''IA générative (ChatGPT, Mistral, Gemini...) ?', 'boolean'::question_type, NULL, NULL, NULL, NULL, FALSE, FALSE, NULL, NULL, 14),
    (1401, 'Q14_YES', 14, 14, 'Information/médias', 'Utilises-tu de l''IA générative (ChatGPT, Mistral, Gemini...) ? Usage – Oui', 'multiple_choice'::question_type, NULL, NULL, NULL, NULL, FALSE, FALSE, NULL, '{"question_id": 14, "value": true}'::JSON, 1401),
    (1402, 'Q14_NO', 14, 14, 'Information/médias', 'Utilises-tu de l''IA générative (ChatGPT, Mistral, Gemini...) ? Usage – Non', 'multiple_choice'::question_type, NULL, NULL, NULL, NULL, FALSE, FALSE, NULL, '{"question_id": 14, "value": false}'::JSON, 1402),
    (15, 'Q15', NULL, 15, 'Information/médias', 'Vois-tu des risques dans l''utilisation de l''IA générative ?', 'multiple_choice'::question_type, NULL, NULL, NULL, NULL, FALSE, FALSE, NULL, NULL, 15),
    (16, 'Q16', NULL, 16, 'Formation et insertion professionnelle', 'Dans ta formation, quelle place ont les enjeux de transition écologique et sociale ? Réponse unique', 'single_choice'::question_type, NULL, NULL, NULL, NULL, FALSE, FALSE, NULL, NULL, 16),
    (17, 'Q17_PRESENT', 16, 17, 'Formation et insertion professionnelle', 'Comment évalues-tu la qualité des cours que tu as pu recevoir sur les enjeux de la transition écologique et sociale ?', 'qualitative_scale'::question_type, NULL, NULL, NULL, NULL, FALSE, FALSE, NULL, '{"question_id": 16, "option_codes": ["coeur_de_ma_formation", "cours_obligatoires", "cours_optionnels", "abordes_dans_certains_cours"]}'::JSON, 17),
    (117, 'Q17_ABSENT', 16, 17, 'Formation et insertion professionnelle', 'Souhaiterais-tu que ces enjeux de transition écologique et sociale soient intégrés à ta formation ?', 'single_choice'::question_type, NULL, NULL, NULL, NULL, FALSE, FALSE, NULL, '{"question_id": 16, "option_codes": ["ma_formation_n_aborde_pas_du_tout_ces_sujets"]}'::JSON, 117),
    (18, 'Q18', NULL, 18, 'Formation et insertion professionnelle', 'Quels thèmes liés à la transition écologique et sociale sont pour toi prioritaires pour la formation des étudiant·es (qu''ils soient déjà intégrés ou non dans ta formation actuelle) ? Réponse multiple (maximum 3 réponses)', 'multiple_choice'::question_type, 3, NULL, NULL, NULL, FALSE, FALSE, NULL, NULL, 18),
    (19, 'Q19', NULL, 19, 'Formation et insertion professionnelle', 'Les enjeux écologiques et sociaux comptent-ils dans ton projet professionnel ?', 'single_choice'::question_type, NULL, NULL, NULL, NULL, FALSE, FALSE, NULL, NULL, 19),
    (20, 'Q20', NULL, 20, 'Formation et insertion professionnelle', 'Selon toi, quels sont les principaux freins pour s’orienter vers des métiers engagés pour l''écologie et la solidarité ? Réponse multiple (maximum 3 réponses)', 'multiple_choice'::question_type, 3, NULL, NULL, NULL, FALSE, FALSE, NULL, NULL, 20),
    (21, 'Q21', NULL, 21, 'Campus et cadre de vie', 'Dans ton resto U ou la cafétéria de ton campus, l''offre d''options végétariennes ou végétaliennes te semble :', 'qualitative_scale'::question_type, NULL, NULL, NULL, NULL, FALSE, FALSE, NULL, NULL, 21),
    (22, 'Q22', NULL, 22, 'Campus et cadre de vie', 'Si ton resto U proposait davantage de repas 100 % végétariens (sans viande ni poisson) :', 'single_choice'::question_type, NULL, NULL, NULL, NULL, FALSE, FALSE, NULL, NULL, 22),
    (23, 'Q23', NULL, 23, 'Campus et cadre de vie', 'Parmi les mesures suivantes, lesquelles te semblent les plus urgentes à mettre en place sur ton campus ? Merci de sélectionner entre 1 à 3 réponses dans l''ordre de tes priorités.', 'ranking'::question_type, 3, NULL, NULL, NULL, FALSE, FALSE, NULL, NULL, 23),
    (24, 'Q24', NULL, 24, 'Questions socio-démographiques', 'Quel est ton niveau d''études en cours ?', 'single_choice'::question_type, NULL, NULL, NULL, NULL, FALSE, TRUE, 'education_level', NULL, 24),
    (25, 'Q25', NULL, 25, 'Questions socio-démographiques', 'Dans quel domaine étudies-tu principalement ?', 'single_choice'::question_type, NULL, NULL, NULL, NULL, FALSE, TRUE, NULL, NULL, 25),
    (26, 'Q26', NULL, 26, 'Questions socio-démographiques', 'Dans quel département effectues-tu tes études ?', 'single_choice'::question_type, NULL, NULL, NULL, NULL, FALSE, TRUE, NULL, NULL, 26),
    (27, 'Q27', NULL, 27, 'Questions socio-démographiques', 'Où vis-tu en ce moment ?', 'single_choice'::question_type, NULL, NULL, NULL, NULL, FALSE, TRUE, NULL, NULL, 27),
    (28, 'Q28', NULL, 28, 'Questions socio-démographiques', 'Une fois ton loyer payé (si tu en as un), avec combien vis-tu par mois environ ? N.B. : Cette question interroge le portefeuille d''un·e étudiant·e hors loyer. Si tu n''as pas de loyer, indique l''argent dont tu disposes par mois pour tes dépenses personnelles (factures diverses, courses, hobbies...). Par contre, si tu as un loyer à payer, soustrais son montant avant d''indiquer ton portefeuille mensuel ci-dessous.', 'single_choice'::question_type, NULL, NULL, NULL, NULL, FALSE, TRUE, NULL, NULL, 28),
    (29, 'Q29', NULL, 29, 'Divers', 'Comment as-tu entendu parler de cette consultation ?', 'multiple_choice'::question_type, NULL, NULL, NULL, NULL, FALSE, FALSE, NULL, NULL, 29),
    (30, 'Q30', NULL, 30, 'Divers', 'Y a-t-il quelque chose que tu aurais voulu dire et que ce questionnaire n''a pas abordé ?', 'free_text'::question_type, NULL, NULL, NULL, NULL, TRUE, FALSE, NULL, NULL, 30);

-- Question options: deterministic option_id = question_id * 1000 + per-question sequence
INSERT INTO question_option VALUES
    (1001, 1, 'main', 'oui_formation_initiale', 'Oui, en formation initiale', 1, NULL, FALSE, FALSE, FALSE),
    (1002, 1, 'main', 'oui_reprise_etudes', 'Oui, en reprise d''études', 2, NULL, FALSE, FALSE, FALSE),
    (1003, 1, 'main', 'annee_cesure', 'Je suis en année de césure', 3, NULL, FALSE, FALSE, FALSE),
    (1004, 1, 'main', 'non', 'Non', 4, NULL, FALSE, FALSE, FALSE),
    (2001, 2, 'main', 'femme', 'Femme', 1, NULL, FALSE, FALSE, FALSE),
    (2002, 2, 'main', 'homme', 'Homme', 2, NULL, FALSE, FALSE, FALSE),
    (2003, 2, 'main', 'non_binaire', 'Non-binaire', 3, NULL, FALSE, FALSE, FALSE),
    (2004, 2, 'main', 'prefere_ne_pas_repondre', 'Je préfère ne pas répondre', 4, NULL, FALSE, FALSE, FALSE),
    (4001, 4, 'main', 'a_pied', 'À pied', 1, NULL, FALSE, FALSE, FALSE),
    (4002, 4, 'main', 'en_velo_ou_trottinette', 'En vélo ou trottinette', 2, NULL, FALSE, FALSE, FALSE),
    (4003, 4, 'main', 'en_transports_en_commun_bus_metro_tram_train', 'En transports en commun (bus, métro, tram, train)', 3, NULL, FALSE, FALSE, FALSE),
    (4004, 4, 'main', 'en_covoiturage', 'En covoiturage', 4, NULL, FALSE, FALSE, FALSE),
    (4005, 4, 'main', 'en_voiture_seule', 'En voiture seul·e', 5, NULL, FALSE, FALSE, FALSE),
    (5001, 5, 'matrix_row', 'q5_row_1', 'Sauter un repas', 1, NULL, FALSE, FALSE, FALSE),
    (5002, 5, 'matrix_row', 'q5_row_2', 'Ne pas acheter des produits bio/labellisés et/ou locaux alors que tu l''aurais voulu', 2, NULL, FALSE, FALSE, FALSE),
    (5003, 5, 'matrix_row', 'q5_row_3', 'Ne pas acheter de la viande ou du poisson alors que tu l''aurais voulu', 3, NULL, FALSE, FALSE, FALSE),
    (5004, 5, 'matrix_row', 'q5_row_4', 'Prendre l''avion plutôt que le train parce que c''était moins cher', 4, NULL, FALSE, FALSE, FALSE),
    (5005, 5, 'matrix_row', 'q5_row_5', 'Prendre le bus ou un covoiturage plutôt que le train parce que c''était moins cher', 5, NULL, FALSE, FALSE, FALSE),
    (5006, 5, 'matrix_row', 'q5_row_6', 'Acheter des vêtements très bon marché (ultra fast-fashion)', 6, NULL, FALSE, FALSE, FALSE),
    (5007, 5, 'matrix_row', 'q5_row_7', 'Ne pas utiliser le chauffage chez toi en hiver pour réduire les factures', 7, NULL, FALSE, FALSE, FALSE),
    (5008, 5, 'matrix_row', 'q5_row_8', 'Renoncer à acheter en friperie', 8, NULL, FALSE, FALSE, FALSE),
    (5009, 5, 'matrix_column', 'jamais', 'Jamais', 1, 1, FALSE, FALSE, FALSE),
    (5010, 5, 'matrix_column', 'rarement', 'Rarement', 2, 2, FALSE, FALSE, FALSE),
    (5011, 5, 'matrix_column', 'parfois', 'Parfois', 3, 3, FALSE, FALSE, FALSE),
    (5012, 5, 'matrix_column', 'souvent', 'Souvent', 4, 4, FALSE, FALSE, FALSE),
    (5013, 5, 'matrix_column', 'toujours', 'Toujours', 5, 5, FALSE, FALSE, FALSE),
    (6001, 6, 'main', 'avoir_une_alimentation_qui_ne_me_prenne_pas_trop_de_temps', 'Avoir une alimentation qui ne me prenne pas trop de temps', 1, NULL, FALSE, FALSE, FALSE),
    (6002, 6, 'main', 'avoir_une_alimentation_qui_tienne_compte_d_enjeux_de_sante_ou_nutritionnels', 'Avoir une alimentation qui tienne compte d''enjeux de santé ou nutritionnels', 2, NULL, FALSE, FALSE, FALSE),
    (6003, 6, 'main', 'avoir_une_alimentation_qui_convienne_a_mes_gouts_qui_me_fasse_plaisir', 'Avoir une alimentation qui convienne à mes goûts, qui me fasse plaisir', 3, NULL, FALSE, FALSE, FALSE),
    (6004, 6, 'main', 'avoir_une_alimentation_respectant_des_criteres_environnementaux_ou_ethiques_bio_local_de_saison_amap_commerce_equitable', 'Avoir une alimentation respectant des critères environnementaux ou éthiques (bio, local, de saison, AMAP, commerce équitable...)', 4, NULL, FALSE, FALSE, FALSE),
    (6005, 6, 'main', 'respecter_une_alimentation_vegetarienne_ou_vegan', 'Respecter une alimentation végétarienne ou vegan', 5, NULL, FALSE, FALSE, FALSE),
    (6006, 6, 'main', 'avoir_une_alimentation_pas_chere', 'Avoir une alimentation pas chère', 6, NULL, FALSE, FALSE, FALSE),
    (7001, 7, 'main', 'non_conserve_memes_habitudes', 'Non, j''ai conservé les mêmes habitudes alimentaires', 1, NULL, FALSE, FALSE, FALSE),
    (7002, 7, 'main', 'non_habitudes_changees_avant_etudes', 'Non, mais mes habitudes avaient déjà changé avant mes études.', 2, NULL, FALSE, FALSE, FALSE),
    (7003, 7, 'main', 'non_aimerais_les_changer', 'Non, mais j''aimerais les changer.', 3, NULL, FALSE, FALSE, FALSE),
    (7004, 7, 'main', 'oui_je_les_ai_changees', 'Oui, je les ai changées', 4, NULL, FALSE, FALSE, FALSE),
    (7005, 7, 'main', 'je_ne_sais_pas_ne_souhaite_pas_repondre', 'Je ne sais pas/ne souhaite pas répondre', 5, NULL, FALSE, FALSE, FALSE),
    (8001, 8, 'main', 'pour_des_raisons_financieres', 'Pour des raisons financières', 1, NULL, FALSE, FALSE, FALSE),
    (8002, 8, 'main', 'pour_des_raisons_environnementales_et_ou_ethiques', 'Pour des raisons environnementales et/ou éthiques', 2, NULL, FALSE, FALSE, FALSE),
    (8003, 8, 'main', 'pour_des_raisons_de_sante_nutritionnelles', 'Pour des raisons de santé/nutritionnelles', 3, NULL, FALSE, FALSE, FALSE),
    (8004, 8, 'main', 'pour_des_raisons_gustatives_allergiques_d_intolerance_s', 'Pour des raisons gustatives/allergiques/d''intolérance(s)', 4, NULL, FALSE, FALSE, FALSE),
    (8005, 8, 'main', 'je_ne_sais_pas_ne_souhaite_pas_repondre', 'Je ne sais pas/ne souhaite pas répondre', 5, NULL, FALSE, FALSE, FALSE),
    (901001, 901, 'main', 'dans_un_mouvement_ou_organisation_militante', 'Dans un mouvement ou organisation militant·e', 1, NULL, FALSE, FALSE, FALSE),
    (901002, 901, 'main', 'dans_un_parti_politique', 'Dans un parti politique', 2, NULL, FALSE, FALSE, FALSE),
    (901003, 901, 'main', 'dans_un_syndicat', 'Dans un syndicat', 3, NULL, FALSE, FALSE, FALSE),
    (901004, 901, 'main', 'dans_un_collectif_informel_ex_groupe_de_paires_collectif_local', 'Dans un collectif informel (ex : groupe de pair·es, collectif local)', 4, NULL, FALSE, FALSE, FALSE),
    (901005, 901, 'main', 'dans_une_association_non_etudiante_ou_une_ong', 'Dans une association non étudiante ou une ONG', 5, NULL, FALSE, FALSE, FALSE),
    (901006, 901, 'main', 'dans_une_association_etudiante', 'Dans une association étudiante', 6, NULL, FALSE, FALSE, FALSE),
    (901007, 901, 'main', 'de_facon_individuelle_ex_sensibiliser_mon_entourage_participer_a_des_actions_ponctuelles', 'De façon individuelle (ex : sensibiliser mon entourage, participer à des actions ponctuelles)', 7, NULL, FALSE, FALSE, FALSE),
    (901008, 901, 'main', 'dans_un_syndicat_etudiant', 'Dans un syndicat étudiant', 8, NULL, FALSE, FALSE, FALSE),
    (902001, 902, 'main', 'le_manque_ou_absence_d_initiatives_qui_m_interessent', 'Le manque ou absence d''initiatives qui m''intéressent', 1, NULL, FALSE, FALSE, FALSE),
    (902002, 902, 'main', 'je_ne_sais_pas_ne_souhaite_pas_repondre', 'Je ne sais pas/ne souhaite pas répondre', 2, NULL, FALSE, FALSE, FALSE),
    (902003, 902, 'main', 'ca_ne_m_interesse_pas_je_ne_souhaite_pas_m_engager', 'Ca ne m''intéresse pas, je ne souhaite pas m''engager', 3, NULL, FALSE, FALSE, FALSE),
    (902004, 902, 'main', 'je_ne_sais_pas_quelle_pourrait_etre_ma_contribution', 'Je ne sais pas quelle pourrait être ma contribution', 4, NULL, FALSE, FALSE, FALSE),
    (902005, 902, 'main', 'le_manque_de_temps', 'Le manque de temps', 5, NULL, FALSE, FALSE, FALSE),
    (902006, 902, 'main', 'je_ne_crois_pas_a_l_engagement_comme_une_solution_pour_construire_la_societe_de_demain', 'Je ne crois pas à l''engagement comme une solution pour construire la société de demain.', 6, NULL, FALSE, FALSE, FALSE),
    (902007, 902, 'main', 'le_manque_de_ressources_financieres_et_ou_materielles', 'Le manque de ressources financières et/ou matérielles', 7, NULL, FALSE, FALSE, FALSE),
    (902008, 902, 'main', 'le_manque_ou_absence_dinitiatives_autour_de_moi_a_proximite_de_chez_moi_ou_de_mon_campus', 'Le manque ou absence d’initiatives autour de moi - à proximité de chez moi ou de mon campus', 8, NULL, FALSE, FALSE, FALSE),
    (902009, 902, 'main', 'le_manque_dinformation_sur_les_initiatives_existantes', 'Le manque d’information sur les initiatives existantes.', 9, NULL, FALSE, FALSE, FALSE),
    (10001, 10, 'main', 'la_charge_de_travail_scolaire_revisions_exposes_projets_de_groupe', 'La charge de travail scolaire (révisions, exposés, projets de groupe...)', 1, NULL, FALSE, FALSE, FALSE),
    (10002, 10, 'main', 'un_emploi_du_temps_trop_irregulier_pour_s_investir_regulierement_et_ou_durablement', 'Un emploi du temps trop irrégulier pour s''investir régulièrement et/ou durablement', 2, NULL, FALSE, FALSE, FALSE),
    (10003, 10, 'main', 'un_job_alimentaire_ou_etudiant', 'Un job alimentaire ou étudiant', 3, NULL, FALSE, FALSE, FALSE),
    (10004, 10, 'main', 'le_temps_de_trajet_entre_chez_moi_et_les_lieux_d_engagement', 'Le temps de trajet entre chez moi et les lieux d''engagement', 4, NULL, FALSE, FALSE, FALSE),
    (10005, 10, 'main', 'des_contraintes_personnelles_ou_familiales_sante_proche_aidante', 'Des contraintes personnelles ou familiales (santé, proche aidant·e...)', 5, NULL, FALSE, FALSE, FALSE),
    (10006, 10, 'main', 'non_je_n_ai_pas_de_freins_particuliers_concernant_mon_engagement', 'Non, je n''ai pas de freins particuliers concernant mon engagement', 6, NULL, FALSE, FALSE, FALSE),
    (10007, 10, 'main', 'autre', 'Autre', 7, NULL, FALSE, FALSE, FALSE),
    (11001, 11, 'matrix_row', 'q11_deja_fait_referai', 'Déjà fait et je le referai', 1, NULL, FALSE, FALSE, FALSE),
    (11002, 11, 'matrix_row', 'q11_deja_fait_soutiens_sans_refaire', 'Déjà fait et je soutiens la démarche même si je ne pense pas le refaire', 2, NULL, FALSE, FALSE, FALSE),
    (11003, 11, 'matrix_row', 'q11_deja_fait_ne_referai_plus', 'Déjà fait mais je ne le referai pas car je ne soutiens plus la démarche', 3, NULL, FALSE, FALSE, FALSE),
    (11004, 11, 'matrix_row', 'q11_ne_le_ferais_pas_mais_soutiens', 'Je ne le ferais pas, mais je soutiens la démarche', 4, NULL, FALSE, FALSE, FALSE),
    (11005, 11, 'matrix_row', 'q11_jamais_fait_capable', 'Jamais fait, mais je me sentirais capable de le faire', 5, NULL, FALSE, FALSE, FALSE),
    (11006, 11, 'matrix_row', 'q11_jamais_fait_ne_soutiens_pas', 'Jamais fait et je ne soutiens pas cette démarche', 6, NULL, FALSE, FALSE, FALSE),
    (11007, 11, 'matrix_column', 'q11_col_1', 'Participer à une manifestation', 1, NULL, FALSE, FALSE, FALSE),
    (11008, 11, 'matrix_column', 'q11_col_2', 'Participer à une action de mobilisation (ex: Distribuer des tracts)', 2, NULL, FALSE, FALSE, FALSE),
    (11009, 11, 'matrix_column', 'q11_col_3', 'Animer ou participer à un atelier de sensibilisation', 3, NULL, FALSE, FALSE, FALSE),
    (11010, 11, 'matrix_column', 'q11_col_4', 'Signer une pétition', 4, NULL, FALSE, FALSE, FALSE),
    (11011, 11, 'matrix_column', 'q11_col_5', 'Partager des contenus engagés sur les réseaux sociaux (publiquement ou en privé, sur des groupes)', 5, NULL, FALSE, FALSE, FALSE),
    (11012, 11, 'matrix_column', 'q11_col_6', 'Participer à une action de désobéissance civile (blocage, occupation...)', 6, NULL, FALSE, FALSE, FALSE),
    (11013, 11, 'matrix_column', 'q11_col_7', 'Organiser une activité engagée dans le cadre de mes cours', 7, NULL, FALSE, FALSE, FALSE),
    (11014, 11, 'matrix_column', 'q11_col_8', 'M''engager politiquement pour la/les causes que je défends, dans une association, un parti, ou un collectif', 8, NULL, FALSE, FALSE, FALSE),
    (12001, 12, 'main', 'c_est_inutile_voter_ne_change_rien', 'C''est inutile – voter ne change rien', 1, NULL, FALSE, FALSE, FALSE),
    (12002, 12, 'main', 'c_est_une_facon_de_defendre_mes_opinions_et_mes_valeurs', 'C''est une façon de défendre mes opinions et mes valeurs', 2, NULL, FALSE, FALSE, FALSE),
    (12003, 12, 'main', 'c_est_un_devoir_citoyen_voter_c_est_maintenir_notre_democratie', 'C''est un devoir citoyen – voter, c''est maintenir notre démocratie', 3, NULL, FALSE, FALSE, FALSE),
    (12004, 12, 'main', 'je_ne_sais_pas_ne_souhaite_pas_repondre', 'Je ne sais pas/ ne souhaite pas répondre', 4, NULL, FALSE, FALSE, FALSE),
    (12005, 12, 'main', 'c_est_un_moyen_indirect_d_influencer_les_decisions_politiques', 'C''est un moyen indirect d''influencer les décisions politiques', 5, NULL, FALSE, FALSE, FALSE),
    (12006, 12, 'main', 'c_est_un_acte_qui_a_perdu_de_son_sens_et_sa_valeur_dans_le_systeme_democratique_actuel', 'C''est un acte qui a perdu de son sens et sa valeur dans le système démocratique actuel', 6, NULL, FALSE, FALSE, FALSE),
    (13001, 13, 'matrix_row', 'q13_row_1', 'Culture/politiques culturelles', 1, NULL, FALSE, FALSE, FALSE),
    (13002, 13, 'matrix_row', 'q13_row_2', 'Société (inégalités, discriminations, conditions de vie...)', 2, NULL, FALSE, FALSE, FALSE),
    (13003, 13, 'matrix_row', 'q13_row_3', 'Géopolitique et relations internationales', 3, NULL, FALSE, FALSE, FALSE),
    (13004, 13, 'matrix_row', 'q13_row_4', 'Écologie et climat', 4, NULL, FALSE, FALSE, FALSE),
    (13005, 13, 'matrix_row', 'q13_row_5', 'Politique nationale', 5, NULL, FALSE, FALSE, FALSE),
    (13006, 13, 'matrix_row', 'q13_row_6', 'Économie', 6, NULL, FALSE, FALSE, FALSE),
    (13007, 13, 'matrix_column', 'pas_du_tout', 'Pas du tout', 1, 1, FALSE, FALSE, FALSE),
    (13008, 13, 'matrix_column', 'un_peu', 'Un peu', 2, 2, FALSE, FALSE, FALSE),
    (13009, 13, 'matrix_column', 'beaucoup', 'Beaucoup', 3, 3, FALSE, FALSE, FALSE),
    (13010, 13, 'matrix_column', 'enormement', 'Énormément', 4, 4, FALSE, FALSE, FALSE),
    (13011, 13, 'matrix_column', 'sans_avis', 'Sans avis', 5, 0, FALSE, FALSE, FALSE),
    (1401001, 1401, 'main', 'oui_pour_m_informer_sur_l_actualite', 'Oui – pour m''informer sur l''actualité', 1, NULL, FALSE, FALSE, FALSE),
    (1401002, 1401, 'main', 'oui_pour_m_aider_dans_mes_etudes_redaction_correction_analyse_recherche', 'Oui – pour m''aider dans mes études (rédaction, correction analyse, recherche)', 2, NULL, FALSE, FALSE, FALSE),
    (1401003, 1401, 'main', 'oui_pour_des_recherches_explorer_de_nouveaux_sujets_et_connaissances_dans_mon_interet_personnel', 'Oui – pour des recherches, explorer de nouveaux sujets et connaissances dans mon intérêt personnel', 3, NULL, FALSE, FALSE, FALSE),
    (1401004, 1401, 'main', 'oui_pour_regler_un_probleme_trouver_des_solutions_dans_ma_vie_personnelle', 'Oui – pour régler un problème, trouver des solutions dans ma vie personnelle', 4, NULL, FALSE, FALSE, FALSE),
    (1402001, 1402, 'main', 'non_je_n_utilise_pas_l_ia_generative_car_je_n_en_vois_pas_l_interet', 'Non – je n''utilise pas l''IA générative car je n''en vois pas l''intérêt', 1, NULL, FALSE, FALSE, FALSE),
    (1402002, 1402, 'main', 'non_je_n_utilise_pas_l_ia_generative_car_je_suis_contre', 'Non – je n''utilise pas l''IA générative car je suis contre', 2, NULL, FALSE, FALSE, FALSE),
    (15001, 15, 'main', 'l_impact_environnemental_energie_empreinte_carbone', 'L''impact environnemental (énergie, empreinte carbone)', 1, NULL, FALSE, FALSE, FALSE),
    (15002, 15, 'main', 'les_enjeux_sociaux_conditions_de_travail_exploitation_des_donnees', 'Les enjeux sociaux (conditions de travail, exploitation des données)', 2, NULL, FALSE, FALSE, FALSE),
    (15003, 15, 'main', 'les_biais_et_questions_ethiques_des_algorithmes', 'Les biais et questions éthiques des algorithmes', 3, NULL, FALSE, FALSE, FALSE),
    (15004, 15, 'main', 'la_triche_ou_la_perte_en_autonomie_de_reflexion', 'La triche ou la perte en autonomie de réflexion', 4, NULL, FALSE, FALSE, FALSE),
    (15005, 15, 'main', 'je_ne_vois_pas_de_risque_particulier', 'Je ne vois pas de risque particulier', 5, NULL, FALSE, FALSE, FALSE),
    (15006, 15, 'main', 'je_ne_sais_pas_ne_souahite_pas_repondre', 'Je ne sais pas/ne souahite pas répondre', 6, NULL, FALSE, FALSE, FALSE),
    (16001, 16, 'main', 'coeur_de_ma_formation', 'C''est au cœur de ma formation', 1, NULL, FALSE, FALSE, FALSE),
    (16002, 16, 'main', 'cours_obligatoires', 'J''ai des cours obligatoires sur ces sujets', 2, NULL, FALSE, FALSE, FALSE),
    (16003, 16, 'main', 'cours_optionnels', 'J''ai des cours optionnels sur ces sujets', 3, NULL, FALSE, FALSE, FALSE),
    (16004, 16, 'main', 'abordes_dans_certains_cours', 'Ces sujets sont abordés dans certains cours, sans y être dédiés', 4, NULL, FALSE, FALSE, FALSE),
    (16005, 16, 'main', 'ma_formation_n_aborde_pas_du_tout_ces_sujets', 'Ma formation n''aborde pas du tout ces sujets', 5, NULL, FALSE, FALSE, FALSE),
    (17001, 17, 'main', 'tres_satisfaisant_comprendre_agir', 'Très satisfaisant pour comprendre et agir sur ces enjeux', 1, 5, FALSE, FALSE, FALSE),
    (17002, 17, 'main', 'tres_satisfaisant_comprendre_moins_agir', 'Très satisfaisant pour comprendre mais moins pour agir sur ces enjeux', 2, 4, FALSE, FALSE, FALSE),
    (17003, 17, 'main', 'satisfaisant_comprendre_plus_agir', 'Satisfaisant pour comprendre mais je souhaiterais en avoir plus pour agir sur ces enjeux', 3, 3, FALSE, FALSE, FALSE),
    (17004, 17, 'main', 'moyennement_satisfaisant', 'Moyennement satisfaisant pour comprendre et agir sur ces enjeux', 4, 2, FALSE, FALSE, FALSE),
    (17005, 17, 'main', 'insatisfaisant', 'Insatisfaisant pour comprendre ou agir sur ces enjeux', 5, 1, FALSE, FALSE, FALSE),
    (17006, 17, 'main', 'pas_d_avis', 'Je n''ai pas d''avis', 6, 0, FALSE, FALSE, FALSE),
    (117001, 117, 'main', 'oui_de_facon_obligatoire_pour_toustes_les_etudiantes', 'Oui – de façon obligatoire pour tous·tes les étudiant·es', 1, NULL, FALSE, FALSE, FALSE),
    (117002, 117, 'main', 'oui_de_facon_obligatoire_et_optionnelle_dans_mon_domaine_d_etudes', 'Oui – de façon obligatoire et optionnelle dans mon domaine d''études', 2, NULL, FALSE, FALSE, FALSE),
    (117003, 117, 'main', 'oui_seulement_de_facon_optionnelle_sur_des_cours_specifiques_a_mon_domaine_d_etudes', 'Oui –  seulement de façon optionnelle, sur des cours spécifiques à mon domaine d''études', 3, NULL, FALSE, FALSE, FALSE),
    (117004, 117, 'main', 'non_ca_n_a_pas_sa_place_dans_ma_formation', 'Non – ça n''a pas sa place dans ma formation', 4, NULL, FALSE, FALSE, FALSE),
    (117005, 117, 'main', 'je_ne_sais_pas', 'Je ne sais pas', 5, NULL, FALSE, FALSE, FALSE),
    (18001, 18, 'main', 'biodiversite_et_protection_des_ecosystemes', 'Biodiversité et protection des écosystèmes', 1, NULL, FALSE, FALSE, FALSE),
    (18002, 18, 'main', 'justice_sociale_et_inegalites_environnementales', 'Justice sociale et inégalités environnementales', 2, NULL, FALSE, FALSE, FALSE),
    (18003, 18, 'main', 'alimentation_durable_et_agriculture', 'Alimentation durable et agriculture', 3, NULL, FALSE, FALSE, FALSE),
    (18004, 18, 'main', 'economie_circulaire_et_sobriete', 'Économie circulaire et sobriété', 4, NULL, FALSE, FALSE, FALSE),
    (18005, 18, 'main', 'climat_et_lutte_contre_le_changement_climatique', 'Climat et lutte contre le changement climatique', 5, NULL, FALSE, FALSE, FALSE),
    (18006, 18, 'main', 'responsabilite_des_entreprises_et_des_organisations_rse_rso', 'Responsabilité des entreprises et des organisations (RSE/RSO)', 6, NULL, FALSE, FALSE, FALSE),
    (18007, 18, 'main', 'autre', 'Autre', 7, NULL, FALSE, FALSE, FALSE),
    (19001, 19, 'main', 'oui_c_est_ma_priorite_je_cherche_un_metier_engage', 'Oui – c''est ma priorité, je cherche un métier engagé', 1, NULL, FALSE, FALSE, FALSE),
    (19002, 19, 'main', 'oui_si_ca_s_integre_a_mon_projet_c_est_un_plus', 'Oui – si ça s''intègre à mon projet, c''est un plus', 2, NULL, FALSE, FALSE, FALSE),
    (19003, 19, 'main', 'non_ce_n_est_pas_un_critere_pour_moi', 'Non – ce n''est pas un critère pour moi', 3, NULL, FALSE, FALSE, FALSE),
    (19004, 19, 'main', 'non_ca_ne_m_interesse_pas', 'Non – ça ne m''intéresse pas', 4, NULL, FALSE, FALSE, FALSE),
    (19005, 19, 'main', 'je_ne_sais_pas_encore', 'Je ne sais pas encore', 5, NULL, FALSE, FALSE, FALSE),
    (20001, 20, 'main', 'crainte_dun_manque_de_debouche_professionnel', 'Crainte d’un manque de débouché professionnel', 1, NULL, FALSE, FALSE, FALSE),
    (20002, 20, 'main', 'manque_de_propositions_de_formations_adaptees_qualifiantes', 'Manque de propositions de formations adaptées/qualifiantes', 2, NULL, FALSE, FALSE, FALSE),
    (20003, 20, 'main', 'sentiment_de_ne_pas_avoir_les_competences_necessaires', 'Sentiment de ne pas avoir les compétences nécessaires', 3, NULL, FALSE, FALSE, FALSE),
    (20004, 20, 'main', 'manque_dinformations_sur_les_debouches', 'Manque d’informations sur les débouchés', 4, NULL, FALSE, FALSE, FALSE),
    (20005, 20, 'main', 'inadequation_avec_son_projet_professionnel', 'Inadéquation avec son projet professionnel', 5, NULL, FALSE, FALSE, FALSE),
    (20006, 20, 'main', 'aucun_frein_particulier', 'Aucun frein particulier', 6, NULL, FALSE, FALSE, FALSE),
    (20007, 20, 'main', 'crainte_d_un_salaire_bas', 'Crainte d''un salaire bas', 7, NULL, FALSE, FALSE, FALSE),
    (20008, 20, 'main', 'je_ne_sais_pas_ne_souhaite_pas_repondre', 'Je ne sais pas/ne souhaite pas répondre', 8, NULL, FALSE, FALSE, FALSE),
    (21001, 21, 'main', 'tres_satisfaisante', 'Très satisfaisante - variée, équilibrée, disponible quotidiennement', 1, 4, FALSE, FALSE, FALSE),
    (21002, 21, 'main', 'satisfaisante', 'Satisfaisante - disponible tous les jours même si peu variée', 2, 3, FALSE, FALSE, FALSE),
    (21003, 21, 'main', 'moyennement_satisfaisante', 'Moyennement satisfaisante - quelques options mais limitées en quantité ou peu variées', 3, 2, FALSE, FALSE, FALSE),
    (21004, 21, 'main', 'insatisfaisante', 'Insatisfaisante - disponibilité irrégulière, option unique etc.', 4, 1, FALSE, FALSE, FALSE),
    (21005, 21, 'main', 'pas_d_avis', 'Je ne mange pas au CROUS / je n''ai pas d''avis', 5, 0, FALSE, FALSE, FALSE),
    (22001, 22, 'main', 'j_en_mangerais_systematiquement', 'J''en mangerais systématiquement', 1, NULL, FALSE, FALSE, FALSE),
    (22002, 22, 'main', 'j_en_prendrais_regulierement', 'J''en prendrais régulièrement', 2, NULL, FALSE, FALSE, FALSE),
    (22003, 22, 'main', 'j_en_prendrais_de_temps_en_temps_pour_varier', 'J''en prendrais de temps en temps pour varier', 3, NULL, FALSE, FALSE, FALSE),
    (22004, 22, 'main', 'j_y_gouterais_au_moins_une_fois', 'J''y goûterais au moins une fois', 4, NULL, FALSE, FALSE, FALSE),
    (22005, 22, 'main', 'je_ne_suis_pas_interessee_je_prefere_garder_mon_alimentation_actuelle', 'Je ne suis pas intéressé·e – je préfère garder mon alimentation actuelle', 5, NULL, FALSE, FALSE, FALSE),
    (22006, 22, 'main', 'je_ne_mange_pas_au_crous', 'Je ne mange pas au CROUS', 6, NULL, FALSE, FALSE, FALSE),
    (22007, 22, 'main', 'j_en_mange_deja_vegetarien_dans_mon_ru', 'J''en mange déjà végétarien dans mon RU', 7, NULL, FALSE, FALSE, FALSE),
    (23001, 23, 'main', 'reduction_des_emballages_dechets_et_amelioration_du_tri_poubelles_de_recyclage_composts_gobelets_ou_cups_gourdes_etc', 'Réduction des emballages, déchets et amélioration du tri (poubelles de recyclage, composts / gobelets ou cups, gourdes etc)', 1, NULL, FALSE, FALSE, FALSE),
    (23002, 23, 'main', 'vegetalisation_des_espaces_developpement_des_espaces_verts_arbres_jardins_toits_vegetalises', 'Végétalisation des espaces, développement des espaces verts (arbres, jardins, toits végétalisés)', 2, NULL, FALSE, FALSE, FALSE),
    (23003, 23, 'main', 'amenagement_des_horaires_de_cours_et_dexamens_pour_cause_d_evenements_meteoroplogiques_extremes_chaleur_froid_intemperies', 'Aménagement des horaires de cours et d’examens pour cause d''événements météoroplogiques extrêmes (chaleur/froid/intempéries)', 3, NULL, FALSE, FALSE, FALSE),
    (23004, 23, 'main', 'renovation_thermique_energetique_des_batiments_universitaires_et_crous', 'Rénovation thermique/énergétique des bâtiments universitaires et CROUS', 4, NULL, FALSE, FALSE, FALSE),
    (23005, 23, 'main', 'adoption_d_une_politique_d_achat_responsable_choix_des_fournisseurs_et_produits_en_fonction_de_criteres_durables_impact_carbone_conditions_sociales_de_fabrication_durabilite_des_materiaux_approvisionnement_local_circuits_courts_etc', 'Adoption d''une politique d''achat responsable (choix des fournisseurs et produits en fonction de critères durables : impact carbone, conditions sociales de fabrication, durabilité des matériaux, approvisionnement local, circuits courts etc.)', 5, NULL, FALSE, FALSE, FALSE),
    (23006, 23, 'main', 'aucune_de_ces_options_mon_etablissement_est_deja_correctement_amenage_et_organise_sur_ces_enjeux', 'Aucune de ces options, mon établissement est déjà correctement aménagé et organisé sur ces enjeux.', 6, NULL, FALSE, FALSE, FALSE),
    (23007, 23, 'main', 'adoption_d_une_charte_de_partenariats_responsables_pour_encadrer_les_financeurs_et_partenaires_de_l_etablissement_sur_le_plan_financier_de_la_gouvernance_et_de_l_insertion_professionnelle', 'Adoption d''une charte de partenariats responsables pour encadrer les financeurs et partenaires de l''établissement (sur le plan financier, de la gouvernance et de l''insertion professionnelle)', 7, NULL, FALSE, FALSE, FALSE),
    (23008, 23, 'main', 'accessibilite_du_campus_en_mobilites_douces_transports_en_commun_a_proximite_pistes_cyclables_et_parking_velo_local_a_velo', 'Accessibilité du campus en mobilités douces (transports en commun à proximité, pistes cyclables et parking vélo/local à vélo)', 8, NULL, FALSE, FALSE, FALSE),
    (23009, 23, 'main', 'mise_en_place_de_systemes_de_sobriete_energetique_pour_limiter_le_gaspillage_d_energie_optimiser_l_eclairage_le_chauffage_la_climatisation_limiter_l_impact_du_numerique', 'Mise en place de systèmes de sobriété énergétique pour limiter  le gaspillage d''énergie (optimiser l''éclairage, le chauffage, la climatisation, limiter l''impact du numérique)', 9, NULL, FALSE, FALSE, FALSE),
    (24001, 24, 'main', 'bac+2', 'BTS, BUT, DUT, DEUST ou CPGE', 1, NULL, FALSE, FALSE, FALSE),
    (24002, 24, 'main', 'bac+3', 'Licence, Bachelor ou équivalent (Bac+3)', 2, NULL, FALSE, FALSE, FALSE),
    (24003, 24, 'main', 'master', 'Master, Diplôme d''études approfondies, Diplôme d''études supérieures spécialisées, Diplôme d''ingénieur ou équivalent ou équivalent (Bac+4/+5)', 3, NULL, FALSE, FALSE, FALSE),
    (24004, 24, 'main', 'doctorat', 'Doctorat (Bac+6 et +)', 4, NULL, FALSE, FALSE, FALSE),
    (25001, 25, 'main', 'agronomie', 'Agronomie', 1, NULL, FALSE, FALSE, FALSE),
    (25002, 25, 'main', 'art_design_architecture', 'Art, design, architecture', 2, NULL, FALSE, FALSE, FALSE),
    (25003, 25, 'main', 'audiovisuel_journalisme_medias', 'Audiovisuel, journalisme et médias', 3, NULL, FALSE, FALSE, FALSE),
    (25004, 25, 'main', 'communication_marketing', 'Communication et marketing', 4, NULL, FALSE, FALSE, FALSE),
    (25005, 25, 'main', 'commerce', 'Commerce', 5, NULL, FALSE, FALSE, FALSE),
    (25006, 25, 'main', 'droit_sciences_politiques', 'Droit et sciences politiques', 6, NULL, FALSE, FALSE, FALSE),
    (25007, 25, 'main', 'economie_gestion', 'Economie et gestion', 7, NULL, FALSE, FALSE, FALSE),
    (25008, 25, 'main', 'histoire_geographie_civilisation_archeologie', 'Histoire, géographie, civilisation et archéologie', 8, NULL, FALSE, FALSE, FALSE),
    (25009, 25, 'main', 'hotellerie_tourisme_services', 'Hôtellerie, tourisme et services', 9, NULL, FALSE, FALSE, FALSE),
    (25010, 25, 'main', 'ingenierie', 'Ingénierie (toutes spécialités)', 10, NULL, FALSE, FALSE, FALSE),
    (25011, 25, 'main', 'langues_litterature', 'Langues et littérature', 11, NULL, FALSE, FALSE, FALSE),
    (25012, 25, 'main', 'sante', 'Santé', 12, NULL, FALSE, FALSE, FALSE),
    (25013, 25, 'main', 'sciences_education_travail_social', 'Sciences de l''éducation, travail social', 13, NULL, FALSE, FALSE, FALSE),
    (25014, 25, 'main', 'sciences_environnement_ecologie', 'Sciences de l''environnement et écologie', 14, NULL, FALSE, FALSE, FALSE),
    (25015, 25, 'main', 'sciences_technologies', 'Sciences et technologies', 15, NULL, FALSE, FALSE, FALSE),
    (25016, 25, 'main', 'sciences_humaines_sociales', 'Sciences humaines et sociales (philosophie, sociologie, psychologie)', 16, NULL, FALSE, FALSE, FALSE),
    (25017, 25, 'main', 'sport', 'Sport', 17, NULL, FALSE, FALSE, FALSE),
    (25018, 25, 'main', 'autre', 'Autre', 18, NULL, FALSE, FALSE, FALSE),
    (27001, 27, 'main', 'chez_parents_proches', 'Chez mes parents ou proches (pas de loyer à payer)', 1, NULL, FALSE, FALSE, FALSE),
    (27002, 27, 'main', 'logement_independant_location', 'En logement indépendant – location', 2, NULL, FALSE, FALSE, FALSE),
    (27003, 27, 'main', 'logement_independant_propriete', 'En logement indépendant – propriété ou mis à disposition (pas de loyer à payer)', 3, NULL, FALSE, FALSE, FALSE),
    (27004, 27, 'main', 'residence_universitaire_crous', 'En résidence universitaire CROUS', 4, NULL, FALSE, FALSE, FALSE),
    (27005, 27, 'main', 'residence_universitaire_privee', 'En résidence universitaire privée', 5, NULL, FALSE, FALSE, FALSE),
    (27006, 27, 'main', 'logement_etablissement', 'En logement mis à disposition par mon établissement (ex : INSA)', 6, NULL, FALSE, FALSE, FALSE),
    (27007, 27, 'main', 'pas_de_logement_stable', 'Je n''ai pas de logement stable', 7, NULL, FALSE, FALSE, FALSE),
    (28001, 28, 'main', 'moins_300', 'Moins de 300 €', 1, NULL, FALSE, FALSE, FALSE),
    (28002, 28, 'main', '300_600', 'Entre 300 et 600 €', 2, NULL, FALSE, FALSE, FALSE),
    (28003, 28, 'main', '600_900', 'Entre 600 et 900 €', 3, NULL, FALSE, FALSE, FALSE),
    (28004, 28, 'main', '900_1200', 'Entre 900 et 1 200 €', 4, NULL, FALSE, FALSE, FALSE),
    (28005, 28, 'main', 'plus_1200', 'Plus de 1 200 €', 5, NULL, FALSE, FALSE, FALSE),
    (28006, 28, 'main', 'prefere_ne_pas_repondre', 'Je préfère ne pas répondre', 6, NULL, FALSE, FALSE, FALSE),
    (29001, 29, 'main', 'par_le_crous_ou_le_cnous', 'Par le CROUS ou le CNOUS', 1, NULL, FALSE, FALSE, FALSE),
    (29002, 29, 'main', 'par_mon_etablissement_email_affiche_annonce_en_cours', 'Par mon établissement (email, affiche, annonce en cours...)', 2, NULL, FALSE, FALSE, FALSE),
    (29003, 29, 'main', 'par_les_reseaux_sociaux_hors_reses', 'Par les réseaux sociaux (hors RESES)', 3, NULL, FALSE, FALSE, FALSE),
    (29004, 29, 'main', 'par_le_reses_reseaux_sociaux_newsletter_evenements', 'Par le RESES (réseaux sociaux, newsletter, événements)', 4, NULL, FALSE, FALSE, FALSE),
    (29005, 29, 'main', 'par_le_bouche_a_oreille', 'Par le bouche-à-oreille', 5, NULL, FALSE, FALSE, FALSE),
    (29006, 29, 'main', 'par_une_association_etudiante', 'Par une association étudiante', 6, NULL, FALSE, FALSE, FALSE),
    (29007, 29, 'main', 'autre', 'Autre', 7, NULL, FALSE, FALSE, FALSE);

-- Q26 (department of studies) mirrors the 101 French departments plus fallback
INSERT INTO question_option
SELECT 26000 + d.display_order, 26, 'main', 'dept_' || lower(d.department_code),
       d.department_code || ' - ' || d.department_name, d.display_order, NULL, FALSE, FALSE, FALSE
FROM dim_department d ORDER BY d.display_order;
INSERT INTO question_option VALUES (26102, 26, 'main', 'etablissement_hors_liste', 'Mon établissement n''est pas dans la liste', 102, NULL, FALSE, TRUE, FALSE);
