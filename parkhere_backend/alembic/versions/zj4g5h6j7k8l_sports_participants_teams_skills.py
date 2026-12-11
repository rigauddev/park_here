"""Add participants, teams and skill ratings to sports reservations."""

from alembic import op
import sqlalchemy as sa

revision = "zj4g5h6j7k8l"
down_revision = "zi3f4g5h6j7k"
branch_labels = None
depends_on = None


def upgrade():
    op.create_table(
        "sports_reservation_participants",
        sa.Column("id", sa.String(36), primary_key=True),
        sa.Column("created_at", sa.DateTime(), nullable=False, server_default=sa.func.now()),
        sa.Column("updated_at", sa.DateTime(), nullable=False, server_default=sa.func.now()),
        sa.Column("deleted_at", sa.DateTime(), nullable=True),
        sa.Column("tenant_id", sa.String(36), nullable=False),
        sa.Column("reservation_id", sa.String(36), nullable=False),
        sa.Column("user_id", sa.String(36), nullable=True),
        sa.Column("name", sa.String(255), nullable=False),
        sa.Column("cpf", sa.String(14), nullable=False),
        sa.Column("email", sa.String(255), nullable=True),
        sa.Column("phone", sa.String(20), nullable=True),
        sa.Column("status", sa.String(30), nullable=False, server_default="pending_invite"),
        sa.Column("payment_status", sa.String(20), nullable=False, server_default="pending"),
        sa.Column("payment_amount", sa.Float(), nullable=False, server_default="0"),
        sa.Column("notification_message", sa.Text(), nullable=True),
        sa.Column("invited_at", sa.DateTime(), nullable=True),
        sa.Column("accepted_at", sa.DateTime(), nullable=True),
        sa.ForeignKeyConstraint(["tenant_id"], ["tenants.id"]),
        sa.ForeignKeyConstraint(["reservation_id"], ["sports_field_reservations.id"]),
        sa.ForeignKeyConstraint(["user_id"], ["users.id"]),
        sa.UniqueConstraint("reservation_id", "cpf", name="uq_sports_reservation_participant_cpf"),
    )
    op.create_index("ix_sports_reservation_participants_reservation_id", "sports_reservation_participants", ["reservation_id"])
    op.create_index("ix_sports_reservation_participants_cpf", "sports_reservation_participants", ["cpf"])
    op.create_table(
        "sports_team_assignments",
        sa.Column("id", sa.String(36), primary_key=True),
        sa.Column("created_at", sa.DateTime(), nullable=False, server_default=sa.func.now()),
        sa.Column("updated_at", sa.DateTime(), nullable=False, server_default=sa.func.now()),
        sa.Column("deleted_at", sa.DateTime(), nullable=True),
        sa.Column("reservation_id", sa.String(36), nullable=False),
        sa.Column("participant_id", sa.String(36), nullable=False),
        sa.Column("team", sa.String(30), nullable=False, server_default="blue"),
        sa.Column("role", sa.String(30), nullable=False, server_default="player"),
        sa.Column("position", sa.String(60), nullable=True),
        sa.Column("is_reserve", sa.Boolean(), nullable=False, server_default="0"),
        sa.ForeignKeyConstraint(["reservation_id"], ["sports_field_reservations.id"]),
        sa.ForeignKeyConstraint(["participant_id"], ["sports_reservation_participants.id"]),
        sa.UniqueConstraint("reservation_id", "participant_id", name="uq_sports_team_participant"),
    )
    op.create_table(
        "sports_skill_ratings",
        sa.Column("id", sa.String(36), primary_key=True),
        sa.Column("created_at", sa.DateTime(), nullable=False, server_default=sa.func.now()),
        sa.Column("updated_at", sa.DateTime(), nullable=False, server_default=sa.func.now()),
        sa.Column("deleted_at", sa.DateTime(), nullable=True),
        sa.Column("reservation_id", sa.String(36), nullable=False),
        sa.Column("evaluator_user_id", sa.String(36), nullable=False),
        sa.Column("participant_id", sa.String(36), nullable=False),
        sa.Column("skill_key", sa.String(60), nullable=False),
        sa.Column("rating", sa.Integer(), nullable=False),
        sa.ForeignKeyConstraint(["reservation_id"], ["sports_field_reservations.id"]),
        sa.ForeignKeyConstraint(["evaluator_user_id"], ["users.id"]),
        sa.ForeignKeyConstraint(["participant_id"], ["sports_reservation_participants.id"]),
        sa.UniqueConstraint("reservation_id", "evaluator_user_id", "participant_id", "skill_key", name="uq_sports_skill_rating"),
    )


def downgrade():
    op.drop_table("sports_skill_ratings")
    op.drop_table("sports_team_assignments")
    op.drop_index("ix_sports_reservation_participants_cpf", table_name="sports_reservation_participants")
    op.drop_index("ix_sports_reservation_participants_reservation_id", table_name="sports_reservation_participants")
    op.drop_table("sports_reservation_participants")
