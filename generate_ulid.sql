CREATE EXTENSION IF NOT EXISTS pgcrypto;

CREATE OR REPLACE FUNCTION ulid_timestamp_ms(value timestamptz)
RETURNS bigint
    LANGUAGE sql
    IMMUTABLE
    PARALLEL SAFE
    STRICT
AS $$
    SELECT floor(extract(epoch FROM value) * 1000)::bigint;
$$;

CREATE OR REPLACE FUNCTION hex_to_base(
    hexstr text,
    base_alphabet text
) RETURNS text
    LANGUAGE plpgsql
    IMMUTABLE
    STRICT
AS $$
DECLARE
    bytes bytea := ('\x' || hexstr)::bytea;
    leading_zeroes integer := 0;
    num numeric(40, 0) := 0;
    base numeric(40, 0) := 1;
    byte_value integer;
    byte_values integer[] := ARRAY[]::integer[];
    modulo integer;
    encoded text := '';
BEGIN
    IF length(hexstr) <> 32 THEN
        RAISE EXCEPTION USING
            ERRCODE = '22023',
            MESSAGE = format(
                'hex string must contain 32 characters, got %s',
                length(hexstr)
            );
    END IF;

    IF length(base_alphabet) < 2 THEN
        RAISE EXCEPTION USING
            ERRCODE = '22023',
            MESSAGE = 'base alphabet must contain at least two characters';
    END IF;

    FOR hex_index IN REVERSE ((length(hexstr) / 2) - 1)..0 LOOP
        byte_value := get_byte(bytes, hex_index);

        IF byte_value = 0 THEN
            leading_zeroes := leading_zeroes + 1;
        ELSE
            leading_zeroes := 0;
            num := num + (base * byte_value);
        END IF;

        base := base * 256;
    END LOOP;

    WHILE num > 0 LOOP
        modulo := mod(num, length(base_alphabet));
        num := div(num, length(base_alphabet));
        byte_values := array_append(byte_values, modulo);
    END LOOP;

    FOREACH modulo IN ARRAY byte_values LOOP
        encoded := substr(base_alphabet, modulo + 1, 1) || encoded;
    END LOOP;

    RETURN repeat(substr(base_alphabet, 1, 1), leading_zeroes) || encoded;
END;
$$;

CREATE OR REPLACE FUNCTION generate_ulid(
    output_base text DEFAULT 'base32',
    prefix text DEFAULT NULL,
    delimiter text DEFAULT '_'
) RETURNS text
    LANGUAGE plpgsql
    VOLATILE
AS $$
DECLARE
    unix_time constant bigint := ulid_timestamp_ms(clock_timestamp());
    ulid bytea;
    encoded text;
    base32_alphabet constant text := '0123456789ABCDEFGHJKMNPQRSTVWXYZ';
    base58_alphabet constant text :=
        '123456789ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz';
BEGIN
    IF unix_time < 0 OR unix_time > 281474976710655 THEN
        RAISE EXCEPTION USING
            ERRCODE = '22003',
            MESSAGE = format(
                'ULID timestamp is outside the 48-bit range: %s',
                unix_time
            );
    END IF;

    -- ULID binary layout is a 48-bit timestamp followed by 80 random bits,
    -- with both components encoded most-significant byte first.
    ulid := decode(lpad(to_hex(unix_time), 12, '0'), 'hex')
        || gen_random_bytes(10);
    encoded := encode(ulid, 'hex');

    CASE lower(output_base)
        WHEN 'base32' THEN
            encoded := lpad(hex_to_base(encoded, base32_alphabet), 26, '0');
        WHEN 'base58' THEN
            encoded := hex_to_base(encoded, base58_alphabet);
        WHEN 'uuid' THEN
            NULL;
        ELSE
            RAISE EXCEPTION USING
                ERRCODE = '22023',
                MESSAGE = format('unsupported output base: %s', output_base),
                HINT = 'Use base32, base58, or uuid.';
    END CASE;

    IF prefix IS NOT NULL THEN
        encoded := prefix || delimiter || encoded;
    END IF;

    RETURN encoded;
END;
$$;
