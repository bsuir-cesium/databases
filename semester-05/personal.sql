-- Slouka / PostgreSQL 17. Apply to an empty public schema, atomically.
-- UUIDs are supplied by the caller; no UUIDv7 generator is installed.
BEGIN;
SET LOCAL timezone = 'UTC';
CREATE TABLE users (
 id uuid PRIMARY KEY,
 email text NOT NULL UNIQUE CHECK (btrim(email) <> ''),
 password_hash text NOT NULL CHECK (btrim(password_hash) <> ''),
 email_verified_at timestamptz, onboarding_completed_at timestamptz,
 timezone text NOT NULL,
 notifications_enabled boolean NOT NULL DEFAULT false,
 notification_time time(0) without time zone,
 consent_accepted_at timestamptz NOT NULL,
 consent_version text NOT NULL CHECK (btrim(consent_version) <> ''),
 created_at timestamptz NOT NULL DEFAULT now(), updated_at timestamptz NOT NULL DEFAULT now(),
 CHECK (notification_time IS NULL OR extract(second FROM notification_time) = 0),
 CHECK (NOT notifications_enabled OR notification_time IS NOT NULL)
);
CREATE TABLE devices (
 id uuid PRIMARY KEY, user_id uuid NOT NULL REFERENCES users ON DELETE CASCADE,
 installation_id uuid NOT NULL,
 platform text NOT NULL CHECK (platform IN ('ios','android')),
 push_token text CHECK (btrim(push_token) <> ''),
 permission_status text NOT NULL DEFAULT 'not_determined' CHECK (permission_status IN ('not_determined','denied','authorized','provisional','ephemeral')),
 push_disabled_at timestamptz,
 created_at timestamptz NOT NULL DEFAULT now(), updated_at timestamptz NOT NULL DEFAULT now(),
 UNIQUE (user_id, installation_id)
);
CREATE TABLE refresh_tokens (
 id uuid PRIMARY KEY, device_id uuid NOT NULL REFERENCES devices ON DELETE CASCADE,
 token_hash text NOT NULL UNIQUE CHECK (btrim(token_hash) <> ''),
 created_at timestamptz NOT NULL DEFAULT now(), expires_at timestamptz NOT NULL DEFAULT (now() + interval '720 hours'),
 used_at timestamptz, revoked_at timestamptz,
 CONSTRAINT refresh_tokens_expiry_check CHECK (expires_at > created_at),
 CHECK (used_at >= created_at), CHECK (revoked_at >= created_at)
);
CREATE TABLE email_confirmations (
 id uuid PRIMARY KEY, user_id uuid NOT NULL REFERENCES users ON DELETE CASCADE,
 token_hash text NOT NULL UNIQUE CHECK (btrim(token_hash) <> ''),
 created_at timestamptz NOT NULL DEFAULT now(), expires_at timestamptz NOT NULL,
 used_at timestamptz, revoked_at timestamptz,
 CHECK (expires_at > created_at), CHECK (used_at >= created_at), CHECK (revoked_at >= created_at)
);
CREATE TABLE decks (
 id uuid PRIMARY KEY, user_id uuid NOT NULL REFERENCES users ON DELETE CASCADE,
 name text NOT NULL CHECK (btrim(name) <> ''),
 visibility text NOT NULL DEFAULT 'private' CHECK (visibility IN ('private','by_link','public')),
 created_at timestamptz NOT NULL DEFAULT now(), updated_at timestamptz NOT NULL DEFAULT now(),
 UNIQUE (id, user_id)
);
CREATE TABLE cards (
 id uuid PRIMARY KEY, deck_id uuid NOT NULL REFERENCES decks ON DELETE CASCADE,
 word text NOT NULL CHECK (btrim(word) <> ''),
 note_markdown text,
 ease_factor numeric NOT NULL DEFAULT 2.5 CHECK (ease_factor >= 1.3 AND ease_factor < 'Infinity'::numeric),
 interval_days integer NOT NULL DEFAULT 0 CHECK (interval_days >= 0),
 repetitions integer NOT NULL DEFAULT 0 CHECK (repetitions >= 0),
 next_review_at timestamptz, is_new boolean NOT NULL DEFAULT true, learned_at timestamptz,
 created_at timestamptz NOT NULL DEFAULT now(), updated_at timestamptz NOT NULL DEFAULT now(),
 UNIQUE (id, deck_id)
);
CREATE UNIQUE INDEX cards_deck_word_lower_uq ON cards (deck_id, lower(word));
CREATE TABLE card_meanings (
 id uuid PRIMARY KEY, card_id uuid NOT NULL REFERENCES cards ON DELETE CASCADE,
 definition text NOT NULL CHECK (btrim(definition) <> ''), dictionary_code text CHECK (btrim(dictionary_code) <> ''),
 position integer NOT NULL CHECK (position >= 1), UNIQUE (card_id, position)
);
CREATE TABLE meaning_examples (
 id uuid PRIMARY KEY, meaning_id uuid NOT NULL REFERENCES card_meanings ON DELETE CASCADE,
 text text NOT NULL CHECK (btrim(text) <> ''), position integer NOT NULL CHECK (position >= 1), UNIQUE (meaning_id, position)
);
CREATE TABLE tags (
 id uuid PRIMARY KEY, deck_id uuid NOT NULL REFERENCES decks ON DELETE CASCADE,
 name text NOT NULL CHECK (btrim(name) <> ''), created_at timestamptz NOT NULL DEFAULT now(), UNIQUE (id, deck_id)
);
CREATE UNIQUE INDEX tags_deck_name_lower_uq ON tags (deck_id, lower(name));
CREATE TABLE card_tags (
 card_id uuid NOT NULL, tag_id uuid NOT NULL, deck_id uuid NOT NULL,
 PRIMARY KEY (card_id, tag_id),
 FOREIGN KEY (card_id, deck_id) REFERENCES cards (id, deck_id) ON DELETE CASCADE,
 FOREIGN KEY (tag_id, deck_id) REFERENCES tags (id, deck_id) ON DELETE CASCADE
);
CREATE TABLE practice_sessions (
 id uuid PRIMARY KEY, user_id uuid NOT NULL REFERENCES users ON DELETE CASCADE, deck_id uuid,
 exercise_type text NOT NULL CHECK (exercise_type IN ('sm2','quiz','cramming')),
 direction_mode text CHECK (direction_mode IN ('forward','reverse','random')),
 started_at timestamptz NOT NULL DEFAULT now(), finished_at timestamptz,
 finish_reason text CHECK (finish_reason IN ('completed','interrupted','deck_deleted')),
 FOREIGN KEY (deck_id, user_id) REFERENCES decks (id, user_id) ON DELETE SET NULL (deck_id),
 CHECK ((finished_at IS NULL) = (finish_reason IS NULL)), CHECK (finished_at >= started_at),
 CHECK ((exercise_type = 'quiz' AND direction_mode IS NULL) OR (exercise_type <> 'quiz' AND direction_mode IS NOT NULL)),
 UNIQUE (id, user_id)
);
CREATE TABLE practice_session_cards (
 id uuid PRIMARY KEY, session_id uuid NOT NULL REFERENCES practice_sessions ON DELETE CASCADE,
 card_id uuid REFERENCES cards ON DELETE SET NULL, original_card_id uuid NOT NULL,
 position integer NOT NULL CHECK (position >= 1),
 direction text CHECK (direction IN ('forward','reverse')), question_text text,
 CHECK (card_id IS NULL OR card_id = original_card_id),
 UNIQUE (session_id, original_card_id), UNIQUE (session_id, position), UNIQUE (id, session_id)
);
CREATE TABLE practice_question_options (
 id uuid PRIMARY KEY, session_card_id uuid NOT NULL REFERENCES practice_session_cards ON DELETE CASCADE,
 position integer NOT NULL CHECK (position >= 1), text text NOT NULL CHECK (btrim(text) <> ''), is_correct boolean NOT NULL,
 UNIQUE (session_card_id, position), UNIQUE (session_card_id, text), UNIQUE (id, session_card_id)
);
CREATE UNIQUE INDEX question_one_correct_idx ON practice_question_options (session_card_id) WHERE is_correct;
CREATE TABLE practice_reviews (
 id uuid PRIMARY KEY, user_id uuid NOT NULL REFERENCES users ON DELETE CASCADE,
 event_id uuid NOT NULL, session_card_id uuid NOT NULL, session_id uuid NOT NULL,
 quality smallint CHECK (quality IN (1,2,4,5)), selected_option_id uuid, is_correct boolean,
 accepted_at timestamptz NOT NULL DEFAULT now(),
 result_ease_factor numeric CHECK (result_ease_factor >= 1.3 AND result_ease_factor < 'Infinity'::numeric),
 result_interval_days integer CHECK (result_interval_days >= 0), result_repetitions integer CHECK (result_repetitions >= 0),
 result_next_review_at timestamptz, result_is_new boolean, result_learned_at timestamptz,
 UNIQUE (user_id, event_id), UNIQUE (id, user_id),
 FOREIGN KEY (session_card_id, session_id) REFERENCES practice_session_cards (id, session_id) ON DELETE CASCADE,
 FOREIGN KEY (session_id, user_id) REFERENCES practice_sessions (id, user_id) ON DELETE CASCADE,
 FOREIGN KEY (selected_option_id, session_card_id) REFERENCES practice_question_options (id, session_card_id) ON DELETE NO ACTION DEFERRABLE INITIALLY DEFERRED,
 CHECK ((quality IS NOT NULL AND selected_option_id IS NULL AND is_correct IS NULL) OR
        (quality IS NULL AND selected_option_id IS NOT NULL AND is_correct IS NOT NULL))
);
CREATE TABLE notification_deliveries (
 id uuid PRIMARY KEY, device_id uuid NOT NULL REFERENCES devices ON DELETE CASCADE,
 reminder_date date NOT NULL, timezone text NOT NULL, scheduled_at timestamptz NOT NULL,
 status text NOT NULL DEFAULT 'pending' CHECK (status IN ('pending','processing','sent','failed')),
 attempt_count integer NOT NULL DEFAULT 0 CHECK (attempt_count >= 0),
 last_attempt_at timestamptz, next_attempt_at timestamptz, locked_until timestamptz, sent_at timestamptz,
 provider_message_id text, last_error_code text,
 UNIQUE (device_id, reminder_date),
 CHECK ((status = 'sent') = (sent_at IS NOT NULL)),
 CHECK (status <> 'processing' OR locked_until IS NOT NULL)
);

CREATE INDEX refresh_tokens_device_idx ON refresh_tokens (device_id, expires_at) WHERE used_at IS NULL AND revoked_at IS NULL;
CREATE INDEX refresh_tokens_device_all_idx ON refresh_tokens (device_id);
CREATE INDEX email_confirmations_user_idx ON email_confirmations (user_id, created_at DESC);
CREATE INDEX decks_user_idx ON decks (user_id);
CREATE INDEX decks_public_idx ON decks (created_at) WHERE visibility = 'public';
CREATE INDEX cards_due_idx ON cards (deck_id, next_review_at) WHERE NOT is_new;
CREATE INDEX cards_new_idx ON cards (deck_id) WHERE is_new;
CREATE INDEX card_tags_tag_idx ON card_tags (tag_id, deck_id);
CREATE INDEX practice_sessions_user_idx ON practice_sessions (user_id, started_at);
CREATE INDEX practice_sessions_deck_idx ON practice_sessions (deck_id, user_id);
CREATE INDEX session_cards_card_idx ON practice_session_cards (card_id);
CREATE INDEX reviews_user_time_idx ON practice_reviews (user_id, accepted_at);
CREATE INDEX reviews_session_card_idx ON practice_reviews (session_card_id, session_id);
CREATE INDEX reviews_session_user_idx ON practice_reviews (session_id, user_id);
CREATE INDEX reviews_option_idx ON practice_reviews (selected_option_id, session_card_id);
CREATE INDEX deliveries_queue_idx ON notification_deliveries (status, next_attempt_at, scheduled_at) WHERE status IN ('pending','failed','processing');

CREATE FUNCTION touch_updated_at() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN NEW.updated_at := clock_timestamp(); RETURN NEW; END $$;
DO $$ DECLARE t text; BEGIN
 FOREACH t IN ARRAY ARRAY['users','devices','decks','cards'] LOOP
 EXECUTE format('CREATE TRIGGER touch_updated_at BEFORE UPDATE ON %I FOR EACH ROW EXECUTE FUNCTION touch_updated_at()',t);
 END LOOP;
END $$;
CREATE FUNCTION check_timezone() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
 IF NOT EXISTS (SELECT 1 FROM pg_timezone_names WHERE name = NEW.timezone) THEN
 RAISE EXCEPTION 'Unknown timezone: %', NEW.timezone USING ERRCODE='23514'; END IF;
 RETURN NEW;
END $$;
CREATE TRIGGER users_timezone BEFORE INSERT OR UPDATE ON users FOR EACH ROW EXECUTE FUNCTION check_timezone();
CREATE TRIGGER deliveries_timezone BEFORE INSERT OR UPDATE ON notification_deliveries FOR EACH ROW EXECUTE FUNCTION check_timezone();

CREATE FUNCTION close_deleted_deck_sessions() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
 UPDATE practice_sessions SET finished_at = clock_timestamp(), finish_reason = 'deck_deleted'
 WHERE deck_id = OLD.id AND finished_at IS NULL;
 RETURN OLD;
END $$;
CREATE TRIGGER close_sessions BEFORE DELETE ON decks FOR EACH ROW EXECUTE FUNCTION close_deleted_deck_sessions();

-- Cross-row constraints that cannot be expressed as CHECK or FK.
CREATE FUNCTION validate_session_card() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE s practice_sessions; d uuid;
BEGIN
 SELECT * INTO STRICT s FROM practice_sessions WHERE id = NEW.session_id FOR SHARE;
 IF TG_OP = 'UPDATE' AND (NEW.original_card_id <> OLD.original_card_id OR NEW.session_id <> OLD.session_id OR NEW.position <> OLD.position OR NEW.direction IS DISTINCT FROM OLD.direction OR NEW.question_text IS DISTINCT FROM OLD.question_text) THEN
 RAISE EXCEPTION 'Issued session item is immutable' USING ERRCODE='23514'; END IF;
 IF NEW.card_id IS NOT NULL THEN
 SELECT deck_id INTO d FROM cards WHERE id = NEW.card_id;
 IF d IS DISTINCT FROM s.deck_id THEN RAISE EXCEPTION 'Card is outside session deck' USING ERRCODE='23514'; END IF;
 END IF;
 IF (s.exercise_type = 'quiz' AND (NEW.question_text IS NULL OR btrim(NEW.question_text) = '' OR NEW.direction IS NOT NULL)) OR
    (s.exercise_type <> 'quiz' AND (NEW.direction IS NULL OR NEW.question_text IS NOT NULL)) THEN
 RAISE EXCEPTION 'Question fields do not match exercise type' USING ERRCODE='23514'; END IF;
 RETURN NEW;
END $$;
CREATE TRIGGER session_card_valid BEFORE INSERT OR UPDATE ON practice_session_cards FOR EACH ROW EXECUTE FUNCTION validate_session_card();

CREATE FUNCTION validate_review() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE mode text; correct boolean;
BEGIN
 SELECT exercise_type INTO mode FROM practice_sessions WHERE id = NEW.session_id;
 IF mode = 'quiz' THEN
 SELECT is_correct INTO correct FROM practice_question_options WHERE id = NEW.selected_option_id AND session_card_id = NEW.session_card_id;
 IF NEW.quality IS NOT NULL OR correct IS NULL OR NEW.is_correct IS DISTINCT FROM correct THEN
 RAISE EXCEPTION 'Invalid quiz result' USING ERRCODE='23514'; END IF;
 ELSIF NEW.quality IS NULL THEN RAISE EXCEPTION 'Self assessment required' USING ERRCODE='23514'; END IF;
 IF mode = 'sm2' THEN
 IF NEW.result_ease_factor IS NULL OR NEW.result_interval_days IS NULL OR NEW.result_repetitions IS NULL OR NEW.result_next_review_at IS NULL OR NEW.result_is_new IS NULL THEN
 RAISE EXCEPTION 'SM2 result required' USING ERRCODE='23514'; END IF;
 ELSIF NEW.result_ease_factor IS NOT NULL OR NEW.result_interval_days IS NOT NULL OR NEW.result_repetitions IS NOT NULL OR NEW.result_next_review_at IS NOT NULL OR NEW.result_is_new IS NOT NULL OR NEW.result_learned_at IS NOT NULL THEN
 RAISE EXCEPTION 'Only SM2 has result fields' USING ERRCODE='23514'; END IF;
 RETURN NEW;
END $$;
CREATE TRIGGER review_valid BEFORE INSERT OR UPDATE ON practice_reviews FOR EACH ROW EXECUTE FUNCTION validate_review();
-- Checked at transaction end, allowing creation of the question and all options together.
CREATE FUNCTION check_question_options() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE q uuid; mode text; n integer; correct integer;
BEGIN
 IF TG_TABLE_NAME = 'practice_session_cards' THEN q := COALESCE(NEW.id, OLD.id);
 ELSE q := COALESCE(NEW.session_card_id, OLD.session_card_id); END IF;
 SELECT s.exercise_type INTO mode FROM practice_session_cards c JOIN practice_sessions s ON s.id=c.session_id WHERE c.id=q;
 IF NOT FOUND THEN RETURN NULL; END IF;
 SELECT count(*), count(*) FILTER (WHERE is_correct) INTO n,correct FROM practice_question_options WHERE session_card_id=q;
 IF (mode='quiz' AND (n < 4 OR correct <> 1)) OR (mode <> 'quiz' AND n <> 0) THEN
 RAISE EXCEPTION 'Quiz requires >=4 distinct options and exactly one correct; other modes have none' USING ERRCODE='23514'; END IF;
 RETURN NULL;
END $$;
CREATE CONSTRAINT TRIGGER question_options_complete AFTER INSERT OR UPDATE ON practice_session_cards DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION check_question_options();
CREATE CONSTRAINT TRIGGER question_options_valid AFTER INSERT OR UPDATE OR DELETE ON practice_question_options DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION check_question_options();
CREATE FUNCTION immutable_option() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN RAISE EXCEPTION 'Issued options cannot be edited' USING ERRCODE='23514'; END $$;
CREATE TRIGGER options_immutable BEFORE UPDATE ON practice_question_options FOR EACH ROW EXECUTE FUNCTION immutable_option();
COMMENT ON COLUMN practice_session_cards.original_card_id IS 'Historical UUID, intentionally no FK; retained after card deletion.';
COMMENT ON COLUMN card_tags.deck_id IS 'Technical column for same-deck composite foreign keys.';
COMMENT ON COLUMN practice_reviews.session_id IS 'Technical column for question/session/user composite foreign keys.';
-- Practice integrity hardening (same changes as the laboratory migration).
ALTER TABLE practice_reviews ADD CONSTRAINT reviews_one_answer UNIQUE (session_card_id);
ALTER TABLE practice_session_cards DROP CONSTRAINT practice_session_cards_session_id_fkey;
ALTER TABLE practice_session_cards ADD CONSTRAINT practice_session_cards_session_id_fkey FOREIGN KEY (session_id) REFERENCES practice_sessions ON DELETE NO ACTION DEFERRABLE INITIALLY DEFERRED;
ALTER TABLE practice_reviews DROP CONSTRAINT practice_reviews_session_card_id_session_id_fkey;
ALTER TABLE practice_reviews ADD CONSTRAINT practice_reviews_session_card_id_session_id_fkey FOREIGN KEY (session_card_id,session_id) REFERENCES practice_session_cards(id,session_id) ON DELETE NO ACTION DEFERRABLE INITIALLY DEFERRED;
ALTER TABLE practice_reviews DROP CONSTRAINT practice_reviews_session_id_user_id_fkey;
ALTER TABLE practice_reviews ADD CONSTRAINT practice_reviews_session_id_user_id_fkey FOREIGN KEY (session_id,user_id) REFERENCES practice_sessions(id,user_id) ON DELETE NO ACTION DEFERRABLE INITIALLY DEFERRED;
-- Account deletion must use the explicit routine instead of cascading through history.
ALTER TABLE practice_sessions DROP CONSTRAINT practice_sessions_user_id_fkey;
ALTER TABLE practice_sessions ADD CONSTRAINT practice_sessions_user_id_fkey FOREIGN KEY(user_id) REFERENCES users ON DELETE NO ACTION DEFERRABLE INITIALLY DEFERRED;
ALTER TABLE practice_reviews DROP CONSTRAINT practice_reviews_user_id_fkey;
ALTER TABLE practice_reviews ADD CONSTRAINT practice_reviews_user_id_fkey FOREIGN KEY(user_id) REFERENCES users ON DELETE NO ACTION DEFERRABLE INITIALLY DEFERRED;
ALTER TABLE cards ADD CONSTRAINT cards_progress_consistent CHECK (
 (is_new AND ease_factor=2.5 AND interval_days=0 AND repetitions=0 AND next_review_at IS NULL AND learned_at IS NULL)
 OR (NOT is_new AND interval_days>=1 AND next_review_at IS NOT NULL));

CREATE FUNCTION protect_session() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
 IF NEW.id IS DISTINCT FROM OLD.id OR NEW.user_id IS DISTINCT FROM OLD.user_id OR
 NEW.exercise_type IS DISTINCT FROM OLD.exercise_type OR NEW.direction_mode IS DISTINCT FROM OLD.direction_mode OR
 NEW.started_at IS DISTINCT FROM OLD.started_at OR
 (NEW.deck_id IS DISTINCT FROM OLD.deck_id AND NOT (NEW.deck_id IS NULL AND NOT EXISTS(SELECT 1 FROM decks WHERE id=OLD.deck_id))) THEN
 RAISE EXCEPTION 'Session parameters are immutable' USING ERRCODE='23514'; END IF;
 IF OLD.finished_at IS NOT NULL AND (NEW.finished_at IS DISTINCT FROM OLD.finished_at OR NEW.finish_reason IS DISTINCT FROM OLD.finish_reason) THEN
 RAISE EXCEPTION 'Finished session cannot be reopened or rewritten' USING ERRCODE='23514'; END IF;
 RETURN NEW;
END $$;
CREATE TRIGGER session_protected BEFORE UPDATE ON practice_sessions FOR EACH ROW EXECUTE FUNCTION protect_session();

CREATE FUNCTION protect_parent_identity() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
 IF TG_TABLE_NAME='cards' THEN
 IF NEW.id IS DISTINCT FROM OLD.id OR NEW.deck_id IS DISTINCT FROM OLD.deck_id THEN
 RAISE EXCEPTION 'Card identity and deck are immutable' USING ERRCODE='23514'; END IF;
 ELSE
 IF NEW.id IS DISTINCT FROM OLD.id OR NEW.user_id IS DISTINCT FROM OLD.user_id THEN
 RAISE EXCEPTION 'Deck identity and owner are immutable' USING ERRCODE='23514'; END IF;
 END IF;
 RETURN NEW;
END $$;
CREATE TRIGGER card_identity_protected BEFORE UPDATE ON cards FOR EACH ROW EXECUTE FUNCTION protect_parent_identity();
CREATE TRIGGER deck_identity_protected BEFORE UPDATE ON decks FOR EACH ROW EXECUTE FUNCTION protect_parent_identity();

CREATE FUNCTION immutable_review() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN RAISE EXCEPTION 'Accepted answers cannot be edited' USING ERRCODE='23514'; END $$;
CREATE TRIGGER review_immutable BEFORE UPDATE ON practice_reviews FOR EACH ROW EXECUTE FUNCTION immutable_review();

-- Executes even for direct INSERT: calculation and card update cannot be omitted.
CREATE FUNCTION prepare_review() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE s practice_sessions; item practice_session_cards; c cards; n integer; days integer;
BEGIN
 PERFORM 1 FROM users WHERE id=NEW.user_id FOR UPDATE;
 SELECT * INTO STRICT s FROM practice_sessions WHERE id=NEW.session_id FOR SHARE;
 SELECT * INTO STRICT item FROM practice_session_cards WHERE id=NEW.session_card_id FOR SHARE;
 IF s.user_id<>NEW.user_id OR item.session_id<>s.id THEN
 RAISE EXCEPTION 'Answer owner or session mismatch' USING ERRCODE='23514'; END IF;
 IF EXISTS(SELECT 1 FROM practice_reviews WHERE session_card_id=item.id) THEN
 RAISE EXCEPTION 'Task already answered' USING ERRCODE='23505'; END IF;
 IF item.card_id IS NULL THEN RAISE EXCEPTION 'Card was deleted' USING ERRCODE='23514'; END IF;
 SELECT * INTO STRICT c FROM cards WHERE id=item.card_id FOR UPDATE;
 NEW.accepted_at := clock_timestamp();
 IF s.exercise_type='sm2' THEN
 IF NEW.quality IS NULL OR NEW.quality NOT IN (1,2,4,5) OR NEW.selected_option_id IS NOT NULL OR NEW.is_correct IS NOT NULL THEN
 RAISE EXCEPTION 'Invalid SM2 assessment' USING ERRCODE='23514'; END IF;
 n := CASE WHEN NEW.quality<3 THEN 0 ELSE c.repetitions+1 END;
 days := CASE WHEN NEW.quality<3 OR n=1 THEN 1 WHEN n=2 THEN 6 ELSE floor(c.interval_days*c.ease_factor+0.5)::integer END;
 NEW.result_ease_factor := greatest(1.3,c.ease_factor+0.1-(5-NEW.quality)*(0.08+(5-NEW.quality)*0.02));
 NEW.result_interval_days := days; NEW.result_repetitions := n;
 NEW.result_next_review_at := NEW.accepted_at + days * interval '24 hours';
 NEW.result_is_new := false;
 NEW.result_learned_at := CASE WHEN NEW.quality>=3 THEN coalesce(c.learned_at,NEW.accepted_at) ELSE c.learned_at END;
 UPDATE cards SET ease_factor=NEW.result_ease_factor,interval_days=days,repetitions=n,
 next_review_at=NEW.result_next_review_at,is_new=false,learned_at=NEW.result_learned_at WHERE id=c.id;
 END IF;
 RETURN NEW;
END $$;
-- Trigger names determine execution order: prepare before review_valid.
CREATE TRIGGER review_prepare BEFORE INSERT ON practice_reviews FOR EACH ROW EXECUTE FUNCTION prepare_review();

CREATE FUNCTION accept_practice_answer(p_user uuid,p_event uuid,p_item uuid,p_answer_id uuid,p_quality smallint DEFAULT NULL,p_option uuid DEFAULT NULL)
RETURNS practice_reviews LANGUAGE plpgsql AS $$
DECLARE r practice_reviews; sid uuid; correct boolean;
BEGIN
 PERFORM 1 FROM users WHERE id=p_user FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'User not found' USING ERRCODE='23503'; END IF;
 SELECT * INTO r FROM practice_reviews WHERE user_id=p_user AND event_id=p_event;
 IF FOUND THEN
 IF r.session_card_id IS DISTINCT FROM p_item OR r.quality IS DISTINCT FROM p_quality OR r.selected_option_id IS DISTINCT FROM p_option THEN
 RAISE EXCEPTION 'Event ID reused with different answer' USING ERRCODE='23514'; END IF;
 RETURN r;
 END IF;
 SELECT session_id INTO STRICT sid FROM practice_session_cards WHERE id=p_item;
 IF p_option IS NOT NULL THEN SELECT is_correct INTO correct FROM practice_question_options WHERE id=p_option AND session_card_id=p_item; END IF;
 INSERT INTO practice_reviews(id,user_id,event_id,session_card_id,session_id,quality,selected_option_id,is_correct)
 VALUES(p_answer_id,p_user,p_event,p_item,sid,p_quality,p_option,correct) RETURNING * INTO r;
 RETURN r;
END $$;

CREATE PROCEDURE delete_user(p_user uuid) LANGUAGE plpgsql AS $$
BEGIN
 PERFORM 1 FROM users WHERE id=p_user FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'User not found' USING ERRCODE='23503'; END IF;
 DELETE FROM practice_reviews WHERE user_id=p_user;
 DELETE FROM practice_session_cards WHERE session_id IN (SELECT id FROM practice_sessions WHERE user_id=p_user);
 DELETE FROM practice_sessions WHERE user_id=p_user;
 DELETE FROM users WHERE id=p_user;
END $$;
-- No SECURITY DEFINER: routines run with caller rights; public execution is not granted.
REVOKE ALL ON FUNCTION accept_practice_answer(uuid,uuid,uuid,uuid,smallint,uuid) FROM PUBLIC;
REVOKE ALL ON PROCEDURE delete_user(uuid) FROM PUBLIC;
COMMIT;
