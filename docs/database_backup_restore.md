# VoiceMart AI — PostgreSQL Backup, Restoration & FAISS Recovery

## 1. Automated & Manual Backups

### Managed Cloud Backups
Enable automated daily snapshots and Point-in-Time Recovery (PITR / WAL archiving) on your Managed PostgreSQL provider (Render Postgres, AWS RDS, Cloud SQL). Store off-region snapshots encrypted at rest.

### CLI Backup Script ([database/backup_restore.py](../database/backup_restore.py))
Windows PowerShell:
```powershell
cd C:\Users\aksha\Desktop\voicemartapp\VoiceMart-AI
.\backend\.venv\Scripts\python.exe database\backup_restore.py backup `
  --database-url "postgresql+psycopg://postgres:<DB_PASSWORD>@localhost:5432/voicemart_ai" `
  --output "database\backups\voicemart_backup.dump"
```

Linux / Container Host:
```bash
python3 database/backup_restore.py backup \
  --database-url "$DATABASE_URL" \
  --output "./backups/voicemart_$(date +%F_%H%M).dump"
```

## 2. Restoration & Separate-Database Verification Procedure

Always validate backups against a **separate test database** before relying on them in disaster recovery:
```powershell
.\backend\.venv\Scripts\python.exe database\backup_restore.py restore `
  --database-url "postgresql+psycopg://postgres:<DB_PASSWORD>@localhost:5432/voicemart_ai_restore_test" `
  --input "database\backups\voicemart_backup.dump" `
  --recreate-db
```
The restore utility restores schema, data, indexes, and constraints, then prints verification counts for `categories`, `products`, and `users`.

## 3. Alembic Migrations
Apply schema migrations deterministically before starting the API (`start.sh` executes this automatically):
```bash
alembic upgrade head
```

## 4. FAISS Index Persistence & Recovery
PostgreSQL is the sole authoritative catalog and order store. If the persistent FAISS volume (`/app/data/faiss_index`) is replaced, upgraded, or flagged as corrupted (`faiss_index.corrupted == true` in `/api/v1/health`):
1. Call admin endpoint `POST /api/v1/admin/catalog/rag-rebuild` **or** run in Python:
   ```python
   from app.database.session import SessionLocal
   from app.rag.index_manager import RagIndexManager

   with SessionLocal() as db:
       RagIndexManager().rebuild_index(db)
   ```
2. Both `index.faiss` and `metadata.json` are written atomically (`*.tmp` replace) and checksummed against `rag_index_version`, `embedding_model`, and `embedding_dimension`.
