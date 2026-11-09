"""normalize and uniquely index user phone numbers"""

from alembic import op
import sqlalchemy as sa

revision = "gx4y5z6a7b8c"
down_revision = "gw3x4y5z6a7b"
branch_labels = None
depends_on = None


def upgrade():
    # Normalize legacy masked values before creating the constraint. For an
    # old duplicate, keep the first record and clear the duplicate so the
    # account owner can re-register a verified number explicitly.
    op.execute("UPDATE users SET phone = REGEXP_REPLACE(phone, '[^0-9]', '') WHERE phone IS NOT NULL")
    op.execute("UPDATE users SET phone = SUBSTRING(phone, 3) WHERE phone LIKE '55%' AND CHAR_LENGTH(phone) IN (12, 13)")
    op.execute("""
        UPDATE users u
        JOIN (
            SELECT phone, MIN(id) AS keep_id
            FROM users
            WHERE phone IS NOT NULL AND phone <> ''
            GROUP BY phone
            HAVING COUNT(*) > 1
        ) duplicates ON duplicates.phone = u.phone
        SET u.phone = NULL
        WHERE u.id <> duplicates.keep_id
    """)
    # MySQL allows multiple NULL values, while real phone numbers become unique.
    op.create_index("uq_users_phone", "users", ["phone"], unique=True)


def downgrade():
    op.drop_index("uq_users_phone", table_name="users")
