-- Advisors: funções de texto do turno (20261005070000) com search_path fixo.
alter function pi_inteiro(numeric) set search_path = public;
alter function nome_divisao(divisao) set search_path = public;
alter function frase_divisao(divisao, divisao) set search_path = public;
