// Run initializeSecret once in the editor, then copy MAIL_SECRET from Script properties.
function initializeSecret() {
  const p = PropertiesService.getScriptProperties();
  if (!p.getProperty('MAIL_SECRET')) {
    p.setProperty('MAIL_SECRET', Utilities.getUuid() + Utilities.getUuid());
  }
}
function reply(ok) {
  return ContentService.createTextOutput(JSON.stringify({ok:ok})).setMimeType(ContentService.MimeType.JSON);
}
function equal(a,b) {
  if (typeof a !== 'string' || a.length !== b.length) return false;
  let diff = 0;
  for (let i=0;i<b.length;i++) diff |= a.charCodeAt(i)^b.charCodeAt(i);
  return diff===0;
}
function doPost(e) {
  try {
    const p=PropertiesService.getScriptProperties(), secret=p.getProperty('MAIL_SECRET');
    if (!secret || !e.postData || e.postData.contents.length>4096) return reply(false);
    const request=JSON.parse(e.postData.contents);
    if(typeof request.payload!=='string') return reply(false);
    const expected=Utilities.computeHmacSha256Signature(request.payload,secret,Utilities.Charset.UTF_8)
      .map(x=>('0'+(x&255).toString(16)).slice(-2)).join('');
    if(!equal(request.signature,expected)) return reply(false);
    const d=JSON.parse(request.payload);
    const reset=d.purpose==='reset';
    if (d.purpose && !reset && d.purpose!=='verify') return reply(false);
    if(typeof d.email!=='string'||d.email.length>254||!/^[^\s,@;<>]+@[^\s,@;<>]+\.[^\s,@;<>]+$/.test(d.email)||
       !(reset ? /^r1_[A-Za-z0-9_-]{43}$/ : /^[A-Za-z0-9_-]{43}$/).test(d.token)||!/^[a-f0-9]{32}$/.test(d.nonce)||
       !Number.isInteger(d.ts)||Math.abs(Date.now()/1000-d.ts)>180) return reply(false);
    const lock=LockService.getScriptLock();
    if(!lock.tryLock(5000)) return reply(false);
    try {
      const now=Math.floor(Date.now()/1000);
      const raw=JSON.parse(p.getProperty('MAIL_STATE')||'{"sends":[],"nonces":{}}');
      const sends=raw.sends.filter(x=>x>now-86400);
      const nonces=Object.fromEntries(Object.entries(raw.nonces).filter(([k,v])=>v>now-360));
      if(nonces[d.nonce]||sends.length>=80||MailApp.getRemainingDailyQuota()<1) return reply(false);
      nonces[d.nonce]=now;sends.push(now);
      p.setProperty('MAIL_STATE',JSON.stringify({sends:sends,nonces:nonces}));
      MailApp.sendEmail(d.email,reset?'NEXCHAT — восстановление пароля':'NEXCHAT — подтверждение почты',
        reset?'Код для смены пароля NEXCHAT (15 минут):\n\n'+d.token+'\n\nЕсли вы не запрашивали смену пароля, проигнорируйте письмо.':
        'Ваш код подтверждения NEXCHAT (действителен 30 минут):\n\n'+d.token+'\n\nЕсли вы не регистрировались, проигнорируйте письмо.',
        {name:'NEXCHAT'});
      return reply(true);
    } finally {lock.releaseLock();}
  } catch (_) {return reply(false);}
}
