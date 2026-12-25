-- 014: permite refazer o fechamento de um dia depois de desfazê-lo (o desfeito fica só como histórico).
alter table fechamentos_caixa drop constraint fechamentos_caixa_conta_id_data_key;
create unique index fechamentos_caixa_conta_data_uq on fechamentos_caixa (conta_id, data) where deleted_at is null;
