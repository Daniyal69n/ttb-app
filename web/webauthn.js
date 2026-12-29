(function () {
  const credentialStorageKey = 'ttb-opsdesk-webauthn-credential';

  function decodeBase64Url(value) {
    const padded = value.replace(/-/g, '+').replace(/_/g, '/')
      .padEnd(Math.ceil(value.length / 4) * 4, '=');
    const binary = atob(padded);
    const bytes = new Uint8Array(binary.length);
    for (let index = 0; index < binary.length; index += 1) {
      bytes[index] = binary.charCodeAt(index);
    }
    return bytes;
  }

  function encodeBase64Url(value) {
    const bytes = new Uint8Array(value);
    let binary = '';
    for (let index = 0; index < bytes.length; index += 1) {
      binary += String.fromCharCode(bytes[index]);
    }
    return btoa(binary).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/g, '');
  }

  function serializeCredential(credential) {
    const response = credential.response;
    const serializedResponse = {
      clientDataJSON: encodeBase64Url(response.clientDataJSON),
    };
    if (response.attestationObject) {
      serializedResponse.attestationObject = encodeBase64Url(response.attestationObject);
      if (typeof response.getTransports === 'function') {
        serializedResponse.transports = response.getTransports();
      }
    }
    if (response.authenticatorData) {
      serializedResponse.authenticatorData = encodeBase64Url(response.authenticatorData);
    }
    if (response.signature) {
      serializedResponse.signature = encodeBase64Url(response.signature);
    }
    if (response.userHandle) {
      serializedResponse.userHandle = encodeBase64Url(response.userHandle);
    }
    return {
      id: credential.id,
      rawId: encodeBase64Url(credential.rawId),
      type: credential.type,
      authenticatorAttachment: credential.authenticatorAttachment,
      clientExtensionResults: credential.getClientExtensionResults(),
      response: serializedResponse,
    };
  }

  function decodeCreationOptions(options) {
    options.challenge = decodeBase64Url(options.challenge);
    options.user.id = decodeBase64Url(options.user.id);
    options.excludeCredentials = (options.excludeCredentials || []).map((item) => ({
      ...item,
      id: decodeBase64Url(item.id),
    }));
    return options;
  }

  function decodeRequestOptions(options) {
    options.challenge = decodeBase64Url(options.challenge);
    options.allowCredentials = (options.allowCredentials || []).map((item) => ({
      ...item,
      id: decodeBase64Url(item.id),
    }));
    return options;
  }

  async function invoke(optionsJson, ceremony) {
    try {
      if (!window.isSecureContext || !navigator.credentials) {
        return JSON.stringify({ ok: false, name: 'SecurityError' });
      }
      const options = JSON.parse(optionsJson);
      const credential = await ceremony(options);
      if (!credential) {
        return JSON.stringify({ ok: false, name: 'NotAllowedError' });
      }
      return JSON.stringify({ ok: true, credential: serializeCredential(credential) });
    } catch (error) {
      return JSON.stringify({
        ok: false,
        name: error && typeof error.name === 'string' ? error.name : 'Error',
      });
    }
  }

  window.opsdeskWebAuthn = {
    getBrowserDeviceId: function () {
      const key = 'ttb-opsdesk-web-device-id';
      let deviceId = window.localStorage.getItem(key);
      if (!deviceId) {
        deviceId = window.crypto.randomUUID();
        window.localStorage.setItem(key, deviceId);
      }
      return deviceId;
    },
    getCredentialId: function () {
      return window.localStorage.getItem(credentialStorageKey);
    },
    saveCredentialId: function (credentialId) {
      window.localStorage.setItem(credentialStorageKey, credentialId);
    },
    clearCredentialId: function () {
      window.localStorage.removeItem(credentialStorageKey);
    },
    createCredential: function (optionsJson) {
      return invoke(optionsJson, (options) =>
        navigator.credentials.create({ publicKey: decodeCreationOptions(options) }));
    },
    getAssertion: function (optionsJson) {
      return invoke(optionsJson, (options) =>
        navigator.credentials.get({ publicKey: decodeRequestOptions(options) }));
    },
  };
})();
