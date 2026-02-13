async function encryptValue(client, plaintext) {
  if (plaintext == null) return null;
  const result = await client.query(
    "SELECT pgp_sym_encrypt($1, current_setting('app.encryption_key'), 'cipher-algo=aes256, compress-algo=0') AS encrypted",
    [plaintext]
  );
  return result.rows[0].encrypted;
}

async function decryptValue(client, encryptedBytea) {
  if (encryptedBytea == null) return null;
  const result = await client.query(
    "SELECT pgp_sym_decrypt($1, current_setting('app.encryption_key')) AS decrypted",
    [encryptedBytea]
  );
  return result.rows[0].decrypted;
}

module.exports = { encryptValue, decryptValue };
