import sqlalchemy as sa


def build_metadata(schema):
    metadata = sa.MetaData()
    sa.Table(
        "em_knowledge",
        metadata,
        sa.Column("id", sa.Text(), primary_key=True),
        sa.Column("status", sa.Text(), nullable=False, server_default="pending"),
        sa.UniqueConstraint("status", name="em_knowledge_status_uq"),
        sa.Index("em_knowledge_status_idx", "status"),
        schema=schema,
    )
    return metadata
