#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
python3 - "$@" <<'PY'
import os,secrets,pathlib,shlex,base64,datetime,re,stat,sys,tempfile
p=pathlib.Path('.env')
data_dir=os.path.abspath(os.environ.get('MUSELOOP_DATA_DIR','.data'))
project_key_name='MUSELOOP_PROJECT_CREDENTIAL_KEY'
project_key_only=sys.argv[1:] == ['--project-credential-key']
offline=os.environ.get('MUSELOOP_OFFLINE')
if offline not in (None, '', '0', '1'):
 sys.exit('MUSELOOP_OFFLINE must be 0 or 1')
def random_credential_key():
 return base64.b64encode(secrets.token_bytes(32)).decode()
def credential_keys():
 # AES-256 key sealing chat Bot secrets; keep it with the database backups.
 return f"k{datetime.date.today():%Y%m}:{random_credential_key()}"
def project_credential_key():
 return os.environ.get(project_key_name) or random_credential_key()

def configure_project_credential(text):
 matches = list(re.finditer(rf'(?m)^[ \t]*(?:export[ \t]+)?{project_key_name}[ \t]*=([^\r\n]*)', text))
 if not matches:
  return text + f'\n{project_key_name}={shlex.quote(project_credential_key())}\n'
 match = matches[-1]
 empty = re.fullmatch(r"""[ \t]*(?:""|'')?(?:[ \t]+(#.*))?[ \t]*""", match[1])
 if empty is None:
  return text
 value = shlex.quote(project_credential_key())
 if empty[1]:
  value += ' ' + empty[1]
 return text[:match.start(1)] + value + text[match.end(1):]

def save_existing_env(text):
 target = p.resolve()
 mode = stat.S_IMODE(target.stat().st_mode)
 fd, temporary = tempfile.mkstemp(prefix=f'{target.name}.', dir=target.parent)
 try:
  with os.fdopen(fd, 'w', newline='') as env:
   env.write(text)
   os.fchmod(env.fileno(), mode)
  os.replace(temporary, target)
 finally:
  pathlib.Path(temporary).unlink(missing_ok=True)

if p.exists():
 with p.open(newline='') as env:
  text = env.read()
 added=[]
 if not project_key_only:
  if 'MUSELOOP_DATA_DIR=' not in text:
   text += f'\nMUSELOOP_DATA_DIR={shlex.quote(data_dir)}\n'
   added.append('MUSELOOP_DATA_DIR')
  if 'MUSELOOP_SESSION_SECRET=' not in text:
   text += f'\nMUSELOOP_SESSION_SECRET={secrets.token_hex(32)}\n'
   added.append('MUSELOOP_SESSION_SECRET')
  if 'MUSELOOP_CREDENTIAL_KEYS=' not in text:
   text += f'\nMUSELOOP_CREDENTIAL_KEYS={shlex.quote(credential_keys())}\n'
   added.append('MUSELOOP_CREDENTIAL_KEYS')
 configured = configure_project_credential(text)
 if configured != text:
  added.append(project_key_name)
 if offline in ('0', '1'):
  value='MUSELOOP_OFFLINE='+offline
  updated,n=re.subn(r'(?m)^[ \t]*(?:export[ \t]+)?MUSELOOP_OFFLINE[ \t]*=[^\r\n]*', value, configured)
  if not n:
   updated=configured.rstrip('\n')+'\n'+value+'\n'
  if updated != configured:
   configured=updated
   added.append('MUSELOOP_OFFLINE')
 if added:
  save_existing_env(configured)
 print('Configured '+', '.join(added)+' in existing .env' if added else 'Keeping existing .env')
elif project_key_only:
 sys.exit('Not installed yet. Run ./start.sh first.')
else:
 data={
  'MUSELOOP_SESSION_SECRET': secrets.token_hex(32),
  'MUSELOOP_CREDENTIAL_KEYS': credential_keys(),
  'MUSELOOP_DATA_DIR': data_dir,
  project_key_name: project_credential_key(),
 }
 defaults={
  'COMPOSE_PROJECT_NAME': 'loopforge',
  'MUSELOOP_HTTP_PORT': '8090',
  'MUSELOOP_BIND': '0.0.0.0',
  'MUSELOOP_PUBLIC_URL': '',
  'MUSELOOP_IMAGE': '',
  'MUSELOOP_GITHUB_CLIENT_ID': '',
  'MUSELOOP_BROWSER': '',
 }
 for name, default in defaults.items():
  value=os.environ.get(name)
  if value and value != default:
   data[name]=value
 if offline in ('0', '1'):
  data['MUSELOOP_OFFLINE']=offline
 fd=os.open(str(p),os.O_WRONLY|os.O_CREAT|os.O_EXCL,0o600)
 with os.fdopen(fd,'w') as f: f.write(''.join(f'{k}={shlex.quote(v)}\n' for k,v in data.items()))
 print('Created .env with unique local secrets')
PY
