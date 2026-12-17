-- Проверка банка. Все изменения таблиц откатываются.
BEGIN;
DO $$
DECLARE
    a constant varchar := 'BY00000000000000000000000001';
    b constant varchar := 'BY00000000000000000000000002';
    initial_count bigint;
BEGIN
    SELECT count(*) INTO initial_count FROM payment;
    INSERT INTO office(id,city,name,address) VALUES (-1,'Минск','Тест','Тест');
    INSERT INTO owner(id,phone,type) VALUES (-1,'1','individual'),(-2,'2','legal'),(-3,'3','individual');
    INSERT INTO owner_individual(id,first_name,last_name,passport_series,passport_number,date_of_birth)
      VALUES (-1,'Иван','Иванов','MP','1234567','2000-01-01');
    INSERT INTO owner_legal_entity(id,name_full,unp) VALUES (-2,'Тест ООО','123456789');
    BEGIN
        INSERT INTO account(id,iban,owner_id,office_id) VALUES (-3,a,-3,-1);
        RAISE EXCEPTION USING ERRCODE='P0004', MESSAGE='Missing profile accepted';
    EXCEPTION WHEN raise_exception THEN NULL;
    END;
    INSERT INTO account(id,iban,owner_id,office_id,balance,currency_code)
      VALUES (-1,a,-1,-1,1000,'BYN'),(-2,b,-2,-1,0,'USD');
    BEGIN
        DELETE FROM owner_individual WHERE id=-1;
        RAISE EXCEPTION USING ERRCODE='P0004', MESSAGE='Profile deletion accepted';
    EXCEPTION WHEN raise_exception THEN NULL;
    END;
    BEGIN
        INSERT INTO owner_individual(id,first_name,last_name,passport_series,passport_number,date_of_birth)
          VALUES (-2,'Неверный','Тип','MP','7654321','2000-01-01');
        RAISE EXCEPTION 'Wrong subtype accepted';
    EXCEPTION WHEN foreign_key_violation THEN NULL;
    END;
    BEGIN
        UPDATE account SET currency_code='USD' WHERE id=-1;
        RAISE EXCEPTION USING ERRCODE='P0004', MESSAGE='Currency change accepted';
    EXCEPTION WHEN raise_exception THEN NULL;
    END;
    CALL post_payment(a,'BYN',100,b,'USD',30.5,-1,now());
    IF (SELECT balance FROM account WHERE id=-1) <> 900 OR
       (SELECT balance FROM account WHERE id=-2) <> 30.5 THEN
        RAISE EXCEPTION 'Conversion balances';
    END IF;
    BEGIN
        CALL post_payment(a,'BYN',10,b,'EUR',3,-1,now());
        RAISE EXCEPTION USING ERRCODE='P0004', MESSAGE='Currency mismatch accepted';
    EXCEPTION WHEN raise_exception THEN NULL;
    END;
    BEGIN
        CALL post_payment(a,'BYN',10000,b,'USD',3000,-1,now());
        RAISE EXCEPTION USING ERRCODE='P0004', MESSAGE='Overdraft accepted';
    EXCEPTION WHEN raise_exception THEN NULL;
    END;
    BEGIN
        CALL post_payment(a,'BYN',1.001,b,'USD',1,-1,now());
        RAISE EXCEPTION USING ERRCODE='P0004', MESSAGE='Fractional kopeck accepted';
    EXCEPTION WHEN raise_exception THEN NULL;
    END;
    BEGIN
        INSERT INTO payment_archive(id,from_iban,from_amount,to_amount,payment_date)
          VALUES (-1,'external',10,11,now());
        RAISE EXCEPTION 'Unequal same-currency amounts accepted';
    EXCEPTION WHEN check_violation THEN NULL;
    END;
    IF (SELECT balance FROM account WHERE id=-1) <> 900 OR
       (SELECT count(*) FROM payment) <> initial_count+1 THEN
        RAISE EXCEPTION 'Failed payment was not rolled back';
    END IF;
    CALL post_payment(NULL,'BYN',10,a,'BYN',10,-1,now());
    IF (SELECT balance FROM account WHERE id=-1) <> 910 THEN
        RAISE EXCEPTION 'Cash deposit';
    END IF;
END;
$$;
ROLLBACK;
