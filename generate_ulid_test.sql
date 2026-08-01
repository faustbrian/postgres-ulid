\set ON_ERROR_STOP on

BEGIN;

CREATE OR REPLACE FUNCTION pg_temp.assert_true(
    condition boolean,
    description text
) RETURNS void
    LANGUAGE plpgsql
AS $$
BEGIN
    IF condition IS NOT TRUE THEN
        RAISE EXCEPTION 'not ok - %', description;
    END IF;

    RAISE NOTICE 'ok - %', description;
END;
$$;

SELECT pg_temp.assert_true(
    generate_ulid() ~ '^[0-7][0-9A-HJKMNP-TV-Z]{25}$',
    'canonical ULID uses 26 Crockford Base32 characters'
);

SELECT pg_temp.assert_true(
    ulid_timestamp_ms('1970-01-01 00:00:00.999999+00') = 999,
    'fractional Unix milliseconds are truncated'
);

DO $$
DECLARE
    generated_timestamp bigint;
    transaction_timestamp_ms bigint := ulid_timestamp_ms(
        transaction_timestamp()
    );
BEGIN
    PERFORM pg_sleep(0.1);

    generated_timestamp := (
        'x' || substring(generate_ulid('uuid') from 1 for 12)
    )::bit(48)::bigint;
    PERFORM pg_temp.assert_true(
        generated_timestamp - transaction_timestamp_ms >= 75,
        'timestamp records generation time instead of transaction start'
    );
END;
$$;

SELECT pg_temp.assert_true(
    hex_to_base(
        '01854a260cce8ac27aa31a6650208d85',
        '0123456789ABCDEFGHJKMNPQRSTVWXYZ'
    ) = '1GN52C36EHB17N8RTCS8213C5',
    '128-bit value converts to Crockford Base32'
);

SELECT pg_temp.assert_true(
    hex_to_base(
        '01854a260cce8ac27aa31a6650208d85',
        '123456789ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz'
    ) = 'BtgixbgGeX2fYfQdx2FMn',
    '128-bit value converts to Base58'
);

SELECT pg_temp.assert_true(
    generate_ulid('base58') ~
        '^[123456789ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz]{20,22}$',
    'Base58 output uses the configured alphabet'
);

SELECT pg_temp.assert_true(
    generate_ulid('uuid') ~ '^[0-9a-f]{32}$',
    'UUID-compatible output contains the 128 ULID bits'
);

SELECT pg_temp.assert_true(
    generate_ulid('base32', 'account', '-') ~
        '^account-[0-7][0-9A-HJKMNP-TV-Z]{25}$',
    'prefix and delimiter wrap canonical output'
);

DO $$
BEGIN
    PERFORM generate_ulid('invalid');
    RAISE EXCEPTION 'not ok - unsupported output base is rejected';
EXCEPTION
    WHEN invalid_parameter_value THEN
        RAISE NOTICE 'ok - unsupported output base is rejected';
END;
$$;

DO $$
DECLARE
    generated_count integer;
    distinct_count integer;
    valid_count integer;
BEGIN
    SELECT count(*), count(DISTINCT value),
           count(*) FILTER (
               WHERE value ~ '^[0-7][0-9A-HJKMNP-TV-Z]{25}$'
           )
      INTO generated_count, distinct_count, valid_count
      FROM (
          SELECT generate_ulid() AS value
            FROM generate_series(1, 1000)
      ) generated;

    PERFORM pg_temp.assert_true(
        generated_count = distinct_count,
        '1000 generated ULIDs are unique'
    );
    PERFORM pg_temp.assert_true(
        generated_count = valid_count,
        '1000 generated ULIDs are canonical'
    );
END;
$$;

ROLLBACK;
