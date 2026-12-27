#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
CourseWork4 | Variant 7 "HR Management" | Stage 2 - data generation
=====================================================================
Generates 20 years (2007-01-01 .. 2026-11-30) of realistic HR history and loads it into HR_OLTP.

What is simulated (every rule of the database is respected by construction and then re-validated):
  * company growth, seasonal hiring, tenure- and age-dependent attrition (crisis years, mobilisation);
  * 30 departments, each with a chain of heads (hr.DepartmentHead + head position); deputies of the director;
  * career: promotions, transfers, demotions, merit raises and yearly indexation of salary
    (nominal wage growth approximation, salary always inside the grade range for the current period);
  * contracts (permanent / fixed-term chains / part-time), education, dependents, skills;
  * vacations (24-day annual limit + extra entitlements, no overlaps, seasonal), maternity, study, unpaid leaves;
  * sick leaves, business trips, monthly timesheet, bonuses, performance reviews, trainings, disciplinary actions;
  * recruitment: vacancy -> candidates -> applications for every hire.

Usage examples
  python generate_hr_data.py --dry-run                       # generate + validate in memory only (no database)
  python generate_hr_data.py --dry-run --employees 3000      # quick smoke test
  python generate_hr_data.py --server "LAPTOP-K6GUM27V\\LOCALHOST" --reset      # real load, Windows authentication
  python generate_hr_data.py --server "..." --user sa --password "..." --reset  # SQL authentication

Repeatable: the same --seed always gives the same data.
"""
from __future__ import annotations

import argparse
import bisect
import math
import os
import random
import re
import sys
import time
from collections import defaultdict
from datetime import date

import numpy as np

# ----------------------------------------------------------------------------------------------
# Global constants
# ----------------------------------------------------------------------------------------------
START = date(2007, 1, 1)
END = date(2026, 11, 30)                      # last day of generated history
O0 = START.toordinal()
O_END = END.toordinal()
O_LAST = date(2026, 12, 31).toordinal()
YEARS = list(range(2007, 2027))
NMONTHS = len(YEARS) * 12

# Approximate nominal wage growth in Ukraine (illustrative model, NOT official statistics)
WAGE_GROWTH = {2008: .30, 2009: .05, 2010: .14, 2011: .17, 2012: .12, 2013: .08, 2014: .06, 2015: .19,
               2016: .24, 2017: .37, 2018: .24, 2019: .17, 2020: .10, 2021: .20, 2022: .12, 2023: .10,
               2024: .15, 2025: .12, 2026: .10}


def build_deflator():
    d = {2026: 1.0}
    for y in range(2025, 2005, -1):
        d[y] = d[y + 1] / (1 + WAGE_GROWTH.get(y + 1, .10))
    return d


DEFL = build_deflator()


def year_of(o: int) -> int:
    return date.fromordinal(o).year


def weekday_fix(o: int) -> int:
    """Move Saturday/Sunday back to Friday."""
    return o - max(0, (o - 1) % 7 - 4)


# ----------------------------------------------------------------------------------------------
# Calendar: working days (same fixed holidays as Seed/SEED_REFERENCE.sql)
# ----------------------------------------------------------------------------------------------
def holidays(year: int) -> set:
    h = [(1, 1), (1, 7), (3, 8), (6, 28), (8, 24)]
    if year <= 2017: h.append((5, 1))
    if year <= 2022: h.append((5, 9))
    if year >= 2015: h.append((10, 14))
    if year >= 2017: h.append((12, 25))
    return {date(year, m, d).toordinal() for m, d in h}


def build_calendar():
    n = O_LAST - O0 + 1
    hol = set()
    for y in YEARS:
        hol |= holidays(y)
    wd = np.zeros(n, dtype=np.int32)
    ord2m = [0] * n
    mstart = [0] * NMONTHS
    mend = [0] * NMONTHS
    for i in range(n):
        o = O0 + i
        wd[i] = 1 if ((o - 1) % 7 < 5 and o not in hol) else 0
        d = date.fromordinal(o)
        m = (d.year - 2007) * 12 + d.month - 1
        ord2m[i] = m
        if d.day == 1:
            mstart[m] = o
    for m in range(NMONTHS - 1):
        mend[m] = mstart[m + 1] - 1
    mend[NMONTHS - 1] = O_LAST
    cum0 = [0] + np.cumsum(wd).tolist()
    return cum0, ord2m, mstart, mend


CUM0, ORD2M, MSTART, MEND = build_calendar()


def add_event_days(mat, row: int, s: int, e: int):
    """Add working days of the interval [s, e] to the monthly matrix."""
    m = ORD2M[s - O0]
    m_last = ORD2M[e - O0]
    while True:
        ms = s if s > MSTART[m] else MSTART[m]
        me = e if e < MEND[m] else MEND[m]
        w = CUM0[me - O0 + 1] - CUM0[ms - O0]
        if w:
            mat[row, m] += w
        if m == m_last:
            break
        m += 1


# ----------------------------------------------------------------------------------------------
# Static vocabularies (names come from Faker's uk_UA provider lists)
# ----------------------------------------------------------------------------------------------
try:
    from faker.providers.person.uk_UA import Provider as _P
    FM, FF = list(_P.first_names_male), list(_P.first_names_female)
    LM, LF = list(_P.last_names_male), list(_P.last_names_female)
    MM, MF = list(_P.middle_names_male), list(_P.middle_names_female)
except Exception:  # pragma: no cover
    sys.exit("Install dependencies first:  pip install -r requirements.txt")

_TR = str.maketrans({'а': 'a', 'б': 'b', 'в': 'v', 'г': 'h', 'ґ': 'g', 'д': 'd', 'е': 'e', 'є': 'ye', 'ж': 'zh',
                     'з': 'z', 'и': 'y', 'і': 'i', 'ї': 'yi', 'й': 'y', 'к': 'k', 'л': 'l', 'м': 'm', 'н': 'n',
                     'о': 'o', 'п': 'p', 'р': 'r', 'с': 's', 'т': 't', 'у': 'u', 'ф': 'f', 'х': 'kh', 'ц': 'ts',
                     'ч': 'ch', 'ш': 'sh', 'щ': 'shch', 'ь': '', 'ю': 'yu', 'я': 'ya'})


def translit(s: str) -> str:
    return re.sub(r'[^a-z0-9]', '', s.lower().translate(_TR))


STREETS = ['Шевченка', 'Франка', 'Лесі Українки', 'Грушевського', 'Стуса', 'Бандери', 'Сагайдачного', 'Київська',
           'Львівська', 'Незалежності', 'Миру', 'Соборна', 'Садова', 'Центральна', 'Польова', 'Лугова', 'Весняна',
           'Травнева', 'Зелена', 'Паркова', 'Заводська', 'Шкільна', 'Молодіжна', 'Гагаріна', 'Чорновола', 'Мазепи',
           'Хмельницького', 'Володимирська', 'Дорошенка', 'Наукова', 'Інститутська', 'Академічна', 'Тополева',
           'Квіткова', 'Сонячна', 'Озерна', 'Лісова', 'Річкова', 'Привокзальна', 'Набережна']
OPERATORS = ['50', '63', '66', '67', '68', '73', '93', '95', '96', '97', '98', '99']
PASSPORT_LETTERS = 'АБВГДЕЖИКЛМНПРСТУ'
INSTITUTIONS = ['Львівська політехніка', 'Київський політехнічний інститут', 'Львівський національний університет імені Івана Франка',
                'Київський національний університет імені Тараса Шевченка', 'Харківський політехнічний інститут',
                'Одеський національний університет', 'Дніпровський національний університет', 'Національний університет «Києво-Могилянська академія»',
                'Львівський торговельно-економічний університет', 'Київський національний економічний університет',
                'Національний університет «Одеська юридична академія»', 'Тернопільський національний економічний університет',
                'Вінницький національний технічний університет', 'Запорізький національний університет',
                'Чернівецький національний університет', 'Івано-Франківський національний технічний університет',
                'Прикарпатський національний університет', 'Український католицький університет',
                'Львівський державний університет внутрішніх справ', 'Національний університет водного господарства',
                'Харківський національний університет імені Каразіна', 'Полтавський університет економіки і торгівлі',
                'Луцький національний технічний університет', 'Житомирська політехніка']
SPECIALTIES = ['Інформатика', 'Комп''ютерні науки', 'Програмна інженерія', 'Облік і оподаткування', 'Фінанси і кредит',
               'Економіка підприємства', 'Менеджмент', 'Маркетинг', 'Право', 'Психологія', 'Управління персоналом',
               'Машинобудування', 'Електроніка', 'Будівництво', 'Логістика', 'Міжнародні відносини', 'Журналістика',
               'Прикладна математика', 'Кібербезпека', 'Хімічна технологія']
TRIP_PURPOSES = ['Переговори з клієнтом', 'Участь у конференції', 'Навчання і сертифікація', 'Огляд виробничої площадки',
                 'Аудит філії', 'Встановлення обладнання', 'Виставка', 'Підписання договору', 'Робоча нарада в головному офісі']
DIAGNOSES = ['J06.9', 'J11.1', 'A09', 'I10', 'M54.5', 'K29.7', 'J20.9', 'S93.4', 'N39.0', 'F43.2', 'J18.9', 'B34.9']
DISC_REASONS = ['Запізнення на роботу', 'Порушення правил внутрішнього розпорядку', 'Невиконання службового завдання',
                'Порушення правил охорони праці', 'Недотримання термінів звітності', 'Конфлікт з колегами', 'Некоректне ведення документації']
REVIEW_COMMENTS = {1: 'Результати нижчі за очікування, потрібен план покращення.', 2: 'Частково відповідає вимогам посади.',
                   3: 'Відповідає вимогам посади, виконує завдання вчасно.', 4: 'Стабільно перевиконує плани, надійний фахівець.',
                   5: 'Видатні результати, кандидат на підвищення.'}
TRAINING_TOPICS = ['Охорона праці', 'Пожежна безпека', 'Excel для аналітиків', 'SQL для початківців', 'Python для аналізу даних',
                   'Power BI', 'Управління проєктами', 'Agile та Scrum', 'Лідерство для керівників', 'Ефективні переговори',
                   'Тайм-менеджмент', 'Бізнес-англійська', 'Кадрове діловодство', 'Трудове законодавство', 'Податковий облік',
                   'Міжнародні стандарти фінансової звітності', 'Кібергігієна', 'Активні продажі', 'Сервіс і робота з клієнтами',
                   'Цифровий маркетинг', 'Контроль якості ISO 9001', 'Енергоефективність', 'Перша домедична допомога',
                   'Публічні виступи', 'Емоційний інтелект', 'Адміністрування Windows Server', 'Основи кібербезпеки',
                   'Робота з CRM', 'Договірна робота', 'Бюджетування', 'Аналіз даних у Power BI', 'Основи логістики',
                   'Управління запасами', 'Наставництво', 'Оцінювання персоналу', 'Рекрутинг', 'Копірайтинг',
                   'Цивільна оборона', 'Конфліктологія', 'Інноваційний менеджмент']
TRAINING_LEVELS = ['Базовий курс', 'Просунутий курс', 'Практикум']
TRAINING_PROVIDERS = ['Prometheus', 'Академія підвищення кваліфікації', 'Корпоративний університет', 'Центр «Професіонал»',
                      'Школа бізнесу Львівської політехніки', 'IT Academy', 'Інститут охорони праці', 'Coursera',
                      'Мовна школа «Лінгва»', 'Бізнес-клуб «Лідер»']

# Function (business area) of each department and the staffing pools: (title, hiring weight)
DEPT_FUNC = {
    'Дирекція': 'board', 'Департамент фінансів': 'fin', 'Бухгалтерія': 'fin', 'Планово-економічний відділ': 'fin', 'Казначейство': 'fin',
    'Департамент персоналу': 'hr', 'Відділ кадрів': 'hr', 'Відділ підбору персоналу': 'hr', 'Відділ навчання та розвитку': 'hr',
    'ІТ-департамент': 'it', 'Відділ розробки': 'it', 'Відділ підтримки користувачів': 'it', 'Відділ аналітики даних': 'it',
    'Департамент продажів': 'sales', 'Відділ корпоративних продажів': 'sales', 'Відділ роздрібних продажів': 'sales', 'Call-центр': 'sales',
    'Виробничий департамент': 'prod', 'Цех № 1': 'prod', 'Цех № 2': 'prod', 'Відділ контролю якості': 'prod',
    'Юридичний департамент': 'legal', 'Договірний відділ': 'legal', 'Претензійний відділ': 'legal',
    'Адміністративно-господарський департамент': 'admin', 'Господарський відділ': 'admin', 'Служба охорони': 'admin',
    'Департамент маркетингу': 'mkt', 'Відділ реклами': 'mkt', 'Відділ досліджень ринку': 'mkt'}
DEPT_PARENT = {
    'Департамент фінансів': 'Дирекція', 'Департамент персоналу': 'Дирекція', 'ІТ-департамент': 'Дирекція', 'Департамент продажів': 'Дирекція',
    'Виробничий департамент': 'Дирекція', 'Юридичний департамент': 'Дирекція', 'Адміністративно-господарський департамент': 'Дирекція',
    'Департамент маркетингу': 'Дирекція',
    'Бухгалтерія': 'Департамент фінансів', 'Планово-економічний відділ': 'Департамент фінансів', 'Казначейство': 'Департамент фінансів',
    'Відділ кадрів': 'Департамент персоналу', 'Відділ підбору персоналу': 'Департамент персоналу', 'Відділ навчання та розвитку': 'Департамент персоналу',
    'Відділ розробки': 'ІТ-департамент', 'Відділ підтримки користувачів': 'ІТ-департамент', 'Відділ аналітики даних': 'ІТ-департамент',
    'Відділ корпоративних продажів': 'Департамент продажів', 'Відділ роздрібних продажів': 'Департамент продажів', 'Call-центр': 'Департамент продажів',
    'Цех № 1': 'Виробничий департамент', 'Цех № 2': 'Виробничий департамент', 'Відділ контролю якості': 'Виробничий департамент',
    'Договірний відділ': 'Юридичний департамент', 'Претензійний відділ': 'Юридичний департамент',
    'Господарський відділ': 'Адміністративно-господарський департамент', 'Служба охорони': 'Адміністративно-господарський департамент',
    'Відділ реклами': 'Департамент маркетингу', 'Відділ досліджень ринку': 'Департамент маркетингу'}
DEPT_W = {'Цех № 1': 14, 'Цех № 2': 12, 'Відділ контролю якості': 4, 'Call-центр': 10, 'Відділ роздрібних продажів': 7,
          'Відділ корпоративних продажів': 6, 'Відділ розробки': 9, 'Відділ підтримки користувачів': 5, 'Відділ аналітики даних': 3,
          'Бухгалтерія': 5, 'Планово-економічний відділ': 3, 'Казначейство': 2, 'Відділ кадрів': 2.5, 'Відділ підбору персоналу': 2,
          'Відділ навчання та розвитку': 1.5, 'Договірний відділ': 2, 'Претензійний відділ': 1.5, 'Господарський відділ': 5,
          'Служба охорони': 4, 'Відділ реклами': 2.5, 'Відділ досліджень ринку': 2, 'Дирекція': .3, 'Департамент фінансів': .4,
          'Департамент персоналу': .4, 'ІТ-департамент': .4, 'Департамент продажів': .4, 'Виробничий департамент': .4,
          'Юридичний департамент': .4, 'Адміністративно-господарський департамент': .4, 'Департамент маркетингу': .4}
POOLS = {
    'board': [('Помічник керівника', 5), ('Секретар', 5)],
    'fin': [('Бухгалтер', 30), ('Економіст', 20), ('Діловод', 6), ('Провідний бухгалтер', 6), ('Провідний економіст', 4),
            ('Головний бухгалтер', 0), ('Головний економіст', 0)],
    'hr': [('Діловод', 20), ('Спеціаліст з кадрів', 30), ('HR-менеджер', 20), ('Секретар', 5)],
    'it': [('Технік', 8), ('Інженер', 15), ('Розробник програмного забезпечення', 30), ('Системний адміністратор', 12),
           ('Аналітик даних', 15), ('Старший розробник', 5), ('Старший аналітик', 3)],
    'sales': [('Оператор call-центру', 10), ('Менеджер з продажу', 40), ('Старший менеджер з продажу', 6), ('Адміністратор', 5),
              ('Помічник керівника', 3)],
    'prod': [('Вантажник', 18), ('Технік', 25), ('Інженер', 20), ('Провідний інженер', 8), ('Інженер-проєктувальник', 4)],
    'legal': [('Юрисконсульт', 30), ('Діловод', 8), ('Старший юрисконсульт', 8), ('Секретар', 4)],
    'admin': [('Прибиральник', 15), ("Кур'єр", 10), ('Вантажник', 8), ('Охоронець', 10), ('Адміністратор', 10), ('Секретар', 4), ('Технік', 6)],
    'mkt': [('Маркетолог', 30), ('Менеджер з маркетингу', 20), ('Помічник керівника', 4), ('Діловод', 4)]}
GENERIC_PROMO = [('Керівник групи', 0), ('Головний спеціаліст', 0)]
for _f in POOLS:
    if _f != 'board':
        POOLS[_f] = POOLS[_f] + GENERIC_PROMO
DEPT_POOL = {'Call-центр': [('Оператор call-центру', 80), ('Менеджер з продажу', 10), ('Адміністратор', 5), ('Керівник групи', 0)],
             'Служба охорони': [('Охоронець', 90), ('Адміністратор', 5)],
             'Господарський відділ': [('Прибиральник', 25), ("Кур'єр", 15), ('Вантажник', 15), ('Технік', 10), ('Адміністратор', 10), ('Керівник групи', 0)]}
FUNC_SKILL_GROUPS = {'fin': ['Фінанси'], 'hr': ['HR'], 'it': ['IT'], 'sales': ['Продажі'], 'prod': ['Інше'], 'legal': ['Право'],
                     'admin': ['Інше'], 'mkt': ['Маркетинг'], 'board': ['Менеджмент']}
DEPT_ATTR = {'sales': 2.0, 'prod': 1.2, 'it': 1.0, 'fin': .8, 'hr': .9, 'admin': 1.1, 'legal': .8, 'mkt': 1.0, 'board': .6}
DEPT_ATTR_OVERRIDE = {'Call-центр': 2.2, 'Служба охорони': 1.1}
OT_MEAN = {'prod': 7.0, 'it': 4.0, 'sales': 3.0, 'fin': 3.5, 'hr': 1.5, 'admin': .8, 'legal': 2.0, 'mkt': 2.5, 'board': 1.0}
TRIP_RATE = {'sales': .5, 'it': .2, 'prod': .05, 'admin': .02, 'fin': .08, 'hr': .1, 'legal': .12, 'mkt': .25, 'board': .6}
HEAD_TITLE = {0: 'Генеральний директор', 1: 'Директор департаменту', 2: 'Начальник відділу'}
CRISIS_YEARS = {2009: 1.5, 2014: 1.2, 2015: 1.4, 2020: 1.3, 2022: 1.6}
HAZ_SCALE = [1.0]          # multiplied into the yearly attrition hazard (--attrition)
BASE_HAZARD = [.17, .13, .10, .085, .075, .07, .065, .06, .055, .05, .045]


def dept_level(name: str) -> int:
    if name == 'Дирекція':
        return 0
    return 1 if DEPT_PARENT.get(name) == 'Дирекція' else 2


# ----------------------------------------------------------------------------------------------
# Reference data (read from the database, or an offline mirror of Seed/SEED_REFERENCE.sql for --dry-run)
# ----------------------------------------------------------------------------------------------
OFFLINE_GRADES = [(9000, 15000), (13000, 22000), (20000, 35000), (30000, 50000), (42000, 70000), (55000, 90000),
                  (75000, 120000), (100000, 170000), (150000, 250000), (200000, 400000)]
OFFLINE_POS = {'Прибиральник': 1, "Кур'єр": 1, 'Вантажник': 1, 'Охоронець': 1, 'Секретар': 2, 'Діловод': 2, 'Оператор call-центру': 2,
               'Технік': 2, 'Адміністратор': 2, 'Бухгалтер': 3, 'Економіст': 3, 'Спеціаліст з кадрів': 3, 'Юрисконсульт': 3, 'Інженер': 3,
               'Маркетолог': 3, 'Менеджер з продажу': 3, 'Помічник керівника': 3, 'Провідний бухгалтер': 4, 'Провідний економіст': 4,
               'Провідний інженер': 4, 'HR-менеджер': 4, 'Аналітик даних': 4, 'Розробник програмного забезпечення': 4,
               'Системний адміністратор': 4, 'Менеджер з маркетингу': 4, 'Старший розробник': 5, 'Старший аналітик': 5,
               'Старший юрисконсульт': 5, 'Старший менеджер з продажу': 5, 'Інженер-проєктувальник': 5, 'Керівник групи': 6,
               'Головний бухгалтер': 6, 'Головний економіст': 6, 'Головний спеціаліст': 6, 'Начальник відділу': 7,
               'Директор департаменту': 8, 'Заступник генерального директора': 9, 'Генеральний директор': 10}


class Reference:
    pass


def reference_offline() -> Reference:
    r = Reference()
    names = ['Дирекція'] + [d for d, p in DEPT_PARENT.items() if p == 'Дирекція'] + [d for d, p in DEPT_PARENT.items() if p != 'Дирекція']
    r.dept_id = {n: i + 1 for i, n in enumerate(names)}
    r.pos_id = {t: i + 1 for i, t in enumerate(OFFLINE_POS)}
    r.pos_grade = dict(OFFLINE_POS)
    r.grade_rng = {i + 1: g for i, g in enumerate(OFFLINE_GRADES)}
    r.educ = list(range(1, 8)); r.marital = list(range(1, 5)); r.ctype = list(range(1, 6)); r.vtype = list(range(1, 9))
    r.treason = list(range(1, 11)); r.disc = list(range(1, 5)); r.bonus = list(range(1, 7))
    r.creason = {'Hire': [1], 'Transfer': [2, 3, 4], 'Promotion': [5], 'Demotion': [6], 'SalaryChange': [7, 8], 'Indexation': [9]}
    groups = ['IT'] * 8 + ['Фінанси'] * 4 + ['Право'] * 3 + ['HR'] * 3 + ['Продажі'] * 3 + ['Маркетинг'] * 3 + ['Менеджмент'] * 3 + ['Мови'] * 3 + ['Інше'] * 2
    r.skills = [(i + 1, g) for i, g in enumerate(groups)]
    cn = ['Львів', 'Київ', 'Харків', 'Одеса', 'Дніпро', 'Вінниця', 'Полтава', 'Тернопіль', 'Луцьк', 'Рівне', 'Ужгород', 'Черкаси']
    r.cities = [(i + 1, n) for i, n in enumerate(cn)]
    return r


def reference_from_db(cur) -> Reference:
    r = Reference()
    cur.execute("SELECT DepartmentID, DepartmentName FROM org.Department")
    r.dept_id = {n: i for i, n in cur.fetchall()}
    cur.execute("SELECT PositionID, PositionTitle, GradeID FROM org.Position")
    rows = cur.fetchall()
    r.pos_id = {t: i for i, t, g in rows}
    cur.execute("SELECT GradeID, MinSalary, MaxSalary FROM org.Grade ORDER BY GradeID")
    grades = cur.fetchall()
    gno = {gid: k + 1 for k, (gid, _, _) in enumerate(grades)}
    r.grade_rng = {k + 1: (float(a), float(b)) for k, (_, a, b) in enumerate(grades)}
    r.pos_grade = {t: gno[g] for i, t, g in rows}

    def ids(sql):
        cur.execute(sql)
        return [x[0] for x in cur.fetchall()]
    r.educ = ids("SELECT EducationLevelID FROM ref.EducationLevel ORDER BY 1")
    r.marital = ids("SELECT MaritalStatusID FROM ref.MaritalStatus ORDER BY 1")
    r.ctype = ids("SELECT ContractTypeID FROM ref.ContractType ORDER BY 1")
    r.vtype = ids("SELECT VacationTypeID FROM ref.VacationType ORDER BY 1")
    r.treason = ids("SELECT TerminationReasonID FROM ref.TerminationReason ORDER BY 1")
    r.disc = ids("SELECT DisciplinaryTypeID FROM ref.DisciplinaryType ORDER BY 1")
    r.bonus = ids("SELECT BonusTypeID FROM ref.BonusType ORDER BY 1")
    cur.execute("SELECT ChangeReasonID, Category FROM ref.ChangeReason ORDER BY 1")
    r.creason = defaultdict(list)
    for i, c in cur.fetchall():
        r.creason[c].append(i)
    cur.execute("SELECT SkillID, SkillGroup FROM ref.Skill ORDER BY 1")
    r.skills = [(i, g) for i, g in cur.fetchall()]
    cur.execute("SELECT CityID, CityName FROM ref.City ORDER BY 1")
    r.cities = [(i, n) for i, n in cur.fetchall()]
    return r


def check_reference(r: Reference):
    need = set(OFFLINE_POS) | set(DEPT_FUNC)
    miss = [t for t in OFFLINE_POS if t not in r.pos_id] + [d for d in DEPT_FUNC if d not in r.dept_id]
    if miss or len(r.vtype) < 8 or len(r.treason) < 10 or len(r.creason) < 6 or len(r.bonus) < 6:
        sys.exit("Reference data is incomplete (run Seed/SEED_REFERENCE.sql). Missing: %s" % miss[:5])


# ----------------------------------------------------------------------------------------------
# Domain objects and helpers
# ----------------------------------------------------------------------------------------------
class Emp:
    __slots__ = ('id', 'last', 'first', 'mid', 'gender', 'birth', 'hire', 'term', 'treason', 'dept0', 'title0', 'role', 'head_dept',
                 'level', 'assign', 'sal', 'sal_starts', 'func0', 'contracts', 'married', 'kids', 'spouse', 'city', 'educ', 'workrate',
                 'ctype0', 'kid_births')

    def __init__(self):
        self.term = None; self.treason = None; self.role = 'staff'; self.head_dept = None
        self.kids = []; self.kid_births = []; self.spouse = None


def poisson(rng, lam):
    L = math.exp(-lam); k = 0; p = 1.0
    while True:
        p *= rng.random()
        if p <= L:
            return k
        k += 1


def wchoice(rng, items):
    """items: list of (value, weight)"""
    tot = sum(w for _, w in items)
    x = rng.random() * tot
    for v, w in items:
        x -= w
        if x <= 0:
            return v
    return items[-1][0]


def salary_value(grade_rng, level, year):
    lo, hi = grade_rng
    v = (lo + level * (hi - lo)) * DEFL[year]
    return float(max(round(v / 5) * 5, 50))


def pool_for(dept):
    return DEPT_POOL.get(dept) or POOLS[DEPT_FUNC[dept]]


def pick_title(dept, rng):
    return wchoice(rng, [(t, w) for t, w in pool_for(dept) if w > 0])


def higher_title(dept, grade, ref, rng):
    cands = {}
    for t, _ in pool_for(dept):
        g = ref.pos_grade[t]
        if grade < g <= 6:
            cands.setdefault(g, []).append(t)
    if not cands:
        return None
    return rng.choice(cands[min(cands)])


def lower_title(dept, grade, ref, rng):
    cands = {}
    for t, w in pool_for(dept):
        g = ref.pos_grade[t]
        if g < grade and w > 0:
            cands.setdefault(g, []).append(t)
    if not cands:
        return None
    return rng.choice(cands[max(cands)])


def lateral_target(cur_dept, grade, ref, rng, dept_items):
    for _ in range(6):
        d = wchoice(rng, dept_items)
        if d == cur_dept:
            continue
        pool = [(t, w) for t, w in pool_for(d) if w > 0]
        same = [t for t, _ in pool if ref.pos_grade[t] == grade]
        if same:
            return d, rng.choice(same)
        near = min(pool, key=lambda x: (abs(ref.pos_grade[x[0]] - grade), -x[1]))[0]
        if abs(ref.pos_grade[near] - grade) <= 1:
            return d, near
    return None


def person(rng, gender):
    if gender == 'M':
        return rng.choice(FM), rng.choice(MM), rng.choice(LM)
    return rng.choice(FF), rng.choice(MF), rng.choice(LF)


def head_periods(rng, first_start):
    out = []; s = first_start
    while True:
        e = weekday_fix(s + rng.randint(3 * 365, 9 * 365))
        if e >= O_END - 500:
            out.append((s, None)); break
        out.append((s, e)); s = e + 3
    return out


def choose_exit_reason(rng, gender, year, age):
    """index into the termination-reason list: 0 agreement,1 expiry,2 own wish,3 reduction,4 systematic,5 absenteeism,6 retirement,7 transfer,8 mobilisation,9 death"""
    if age >= 58:
        return wchoice(rng, [(6, .7), (2, .2), (0, .05), (9, .05)])
    items = [(2, .58), (0, .14), (3, .25 if year in CRISIS_YEARS else .06), (5, .02), (4, .03), (7, .03), (1, .04), (9, .002)]
    if year >= 2022 and gender == 'M' and 20 <= age <= 55:
        items.append((8, .12))
    return wchoice(rng, items)


# ----------------------------------------------------------------------------------------------
# Generation of the whole data set
# ----------------------------------------------------------------------------------------------
def generate(ref: Reference, n_total: int, seed: int):
    rng = random.Random(seed)
    nprng = np.random.default_rng(seed)
    T0 = time.time()
    log = lambda msg: print("[%6.1fs] %s" % (time.time() - T0, msg), flush=True)

    dept_items = [(d, DEPT_W[d]) for d in DEPT_W]
    emps: list[Emp] = []

    # ---- heads of departments and deputies of the general director ----
    all_depts = ['Дирекція'] + [d for d in DEPT_FUNC if d != 'Дирекція']
    head_specs = []
    for d in all_depts:
        for s, e in head_periods(rng, date(2007, 1, 8).toordinal()):
            head_specs.append(('head', d, HEAD_TITLE[dept_level(d)], s, e))
    for off in (0, 400):
        for s, e in head_periods(rng, date(2007, 1, 8).toordinal() + off):
            head_specs.append(('deputy', 'Дирекція', 'Заступник генерального директора', s, e))
    for role, d, title, s, e in head_specs:
        x = Emp(); x.role = role; x.dept0 = d; x.title0 = title; x.hire = s; x.term = e
        x.head_dept = d if role == 'head' else None
        x.gender = 'M' if rng.random() < .68 else 'F'
        x.birth = s - int(rng.randint(38, 56) * 365.25) - rng.randint(0, 300)
        x.level = rng.uniform(.3, .8)
        if e is not None:
            age = (e - x.birth) / 365.25
            x.treason = wchoice(rng, [(2, .5), (0, .25), (6, .1 if age > 55 else .02), (3, .1), (7, .05)])
        emps.append(x)
    n_heads = len(emps)

    # ---- regular employees ----
    yw = [3.0] + [1 + .04 * k for k in range(1, 20)]
    yw[-1] *= 11 / 12
    mw_norm = [1.2, 1, 1.2, .9, .9, .9, .7, 1, 1.4, 1.1, .9, .5]
    mw_2007 = [4, 3, 3, 1, .5, .5, .3, .3, .5, .5, .3, .1]
    mw_2026 = mw_norm[:11] + [0]
    for _ in range(n_total - n_heads):
        x = Emp()
        y = wchoice(rng, list(zip(YEARS, yw)))
        mw = mw_2007 if y == 2007 else (mw_2026 if y == 2026 else mw_norm)
        mo = wchoice(rng, list(zip(range(1, 13), mw)))
        dim = (date(y + (mo == 12), mo % 12 + 1, 1).toordinal() - date(y, mo, 1).toordinal())
        h = weekday_fix(date(y, mo, rng.randint(1, dim)).toordinal())
        x.hire = max(h, O0)
        x.dept0 = wchoice(rng, dept_items)
        x.title0 = pick_title(x.dept0, rng)
        x.gender = 'M' if rng.random() < .5 else 'F'
        age = int(min(max(rng.gauss(33, 9), 18), 57))
        x.birth = x.hire - age * 365 - rng.randint(0, 364) - age // 4
        x.level = rng.uniform(.05, .55)
        emps.append(x)

    # sort by hire date and assign IDs / names / attributes
    emps.sort(key=lambda z: (z.hire, 0 if z.role != 'staff' else 1))
    log("employees created: %d (heads/deputies: %d)" % (len(emps), n_heads))
    taxids = set()
    while len(taxids) < len(emps):
        taxids.update(nprng.integers(1_000_000_000, 4_999_999_999, size=len(emps)).tolist())
    taxids = list(taxids)[:len(emps)]
    rng.shuffle(taxids)
    city_w = [(c, (12 if n == 'Львів' else 9 if n == 'Київ' else 5 if n in ('Харків', 'Одеса', 'Дніпро') else 1.0)) for c, n in ref.cities]

    for i, x in enumerate(emps, start=1):
        x.id = i
        x.first, x.mid, x.last = person(rng, x.gender)
        x.func0 = DEPT_FUNC[x.dept0]
        x.city = wchoice(rng, city_w)
        g = ref.pos_grade[x.title0]
        lvl = wchoice(rng, {1: [(0, 3), (1, 7)], 2: [(1, 4), (2, 4), (0, 1)], 3: [(2, 2), (3, 4), (4, 4)], 4: [(3, 3), (4, 6), (5, 1)],
                            5: [(4, 5), (5, 3)]}.get(g, [(4, 5), (5, 4), (6, 1)]))
        x.educ = ref.educ[lvl]
        x.ctype0 = None

    # ---- exits (only for regular staff; heads already have their terms) ----
    for x in emps:
        if x.role != 'staff':
            continue
        fac = DEPT_ATTR_OVERRIDE.get(x.dept0, DEPT_ATTR[x.func0])
        k = 0
        while True:
            s = x.hire + k * 365
            if s > O_END:
                break
            y = year_of(s)
            age = (s - x.birth) / 365.25
            h = BASE_HAZARD[min(k, 10)] * fac * CRISIS_YEARS.get(y, 1.0) * HAZ_SCALE[0]
            if age >= 58:
                h = .30
            if rng.random() < h:
                t = weekday_fix(max(s + int(rng.random() * 365), x.hire + 45))
                if t > O_END:
                    break
                x.term = t
                x.treason = choose_exit_reason(rng, x.gender, year_of(t), (t - x.birth) / 365.25)
                break
            k += 1
    active = sum(1 for x in emps if x.term is None)
    log("active at the end of history: %d" % active)

    # ---- careers: assignments and salary history ----
    R_HIRE = ref.creason['Hire'][0]
    R_PROMO = ref.creason['Promotion'][0]
    R_DEMO = ref.creason['Demotion'][0]
    R_IDX = ref.creason['Indexation'][0]
    for x in emps:
        last_o = x.term if x.term is not None else O_END
        g = ref.pos_grade[x.title0]
        dept, title, level = x.dept0, x.title0, x.level
        assign = [(x.hire, dept, title, R_HIRE)]
        sal = [(x.hire, salary_value(ref.grade_rng[g], level, year_of(x.hire)), R_HIRE)]
        events = {}
        y0, y1 = year_of(x.hire), year_of(last_o)
        for y in range(y0 + 1, y1 + 1):
            j1 = date(y, 1, 1).toordinal()
            if j1 < last_o:
                events[j1] = 'idx'
        can_career = (x.role == 'staff')
        for y in range(y0, y1 + 1):
            if rng.random() < .33:
                d = date(y, rng.choice((4, 10)), 1).toordinal()
                if x.hire + 120 < d < last_o and d not in events:
                    events[d] = 'merit'
            if can_career and rng.random() < .10:
                lo = max(x.hire + 150, date(y, 1, 1).toordinal()); hi = min(last_o - 30, date(y, 12, 31).toordinal())
                if hi > lo:
                    d = weekday_fix(rng.randint(lo, hi))
                    if d > x.hire + 120:
                        events[d] = 'career'
        for d in sorted(events):
            kind = events[d]; y = year_of(d)
            if kind == 'career':
                if d - assign[-1][0] < 120:
                    continue
                r = rng.random(); res = None
                if r < .55:
                    t2 = higher_title(dept, g, ref, rng)
                    if t2:
                        res = (dept, t2, R_PROMO, rng.uniform(.1, .45))
                if res is None and r < .93:
                    lt = lateral_target(dept, g, ref, rng, dept_items)
                    if lt:
                        res = (lt[0], lt[1], rng.choice(ref.creason['Transfer']), level)
                if res is None and r >= .93:
                    t2 = lower_title(dept, g, ref, rng)
                    if t2:
                        res = (dept, t2, R_DEMO, rng.uniform(.5, .9))
                if res is None:
                    continue
                dept, title, reason, level = res
                g = ref.pos_grade[title]
                assign.append((d, dept, title, reason))
                sal.append((d, salary_value(ref.grade_rng[g], level, y), reason))
            elif kind == 'merit':
                level = min(.97, level + rng.uniform(.03, .12))
                sal.append((d, salary_value(ref.grade_rng[g], level, y), rng.choice(ref.creason['SalaryChange'])))
            else:
                sal.append((d, salary_value(ref.grade_rng[g], level, y), R_IDX))
        x.assign, x.sal = assign, sal
        x.sal_starts = [s[0] for s in sal]
    log("careers built: %d assignments, %d salary rows" % (sum(len(x.assign) for x in emps), sum(len(x.sal) for x in emps)))

    # ---- personal data, contracts, dependents ----
    contracts = []
    for x in emps:
        last_o = x.term if x.term is not None else O_END
        age_end = (last_o - x.birth) / 365.25
        x.married = rng.random() < (.15 if age_end < 25 else .6)
        x.workrate = 1.0
        typ = 0 if x.role != 'staff' else wchoice(rng, [(0, .8), (1, .08), (2, .05), (3, .05), (4, .02)])
        if typ == 3: x.workrate = .5
        elif rng.random() < .06: x.workrate = rng.choice((.5, .75))
        s = x.hire; seq = 1; tab = "%06d" % x.id
        while True:
            if typ in (1, 2, 4):
                e = s + 365 * rng.choice((1, 1, 2, 3)) - 1
                if x.term is not None and e >= x.term:
                    contracts.append((x.id, typ, "%s-%d" % (tab, seq), s, x.term, x.workrate)); break
                if x.term is None and e >= O_END:
                    contracts.append((x.id, typ, "%s-%d" % (tab, seq), s, e, x.workrate)); break
                contracts.append((x.id, typ, "%s-%d" % (tab, seq), s, e, x.workrate)); s = e + 1; seq += 1
                if rng.random() < .4:
                    typ = 0
            else:
                contracts.append((x.id, typ, "%s-%d" % (tab, seq), s, x.term, x.workrate)); break
        # dependents
        n_kids = wchoice(rng, [(0, .35), (1, .30), (2, .28), (3, .07)]) if age_end >= 24 else 0
        for _ in range(n_kids):
            lo = x.birth + int(21 * 365.25); hi = min(last_o, O_END)
            if hi > lo:
                x.kid_births.append(rng.randint(lo, hi))
    log("contracts: %d" % len(contracts))

    # ---- event generation: vacations, leaves, trips, trainings, bonuses, reviews ----
    N = len(emps)
    VAC = np.zeros((N + 1, NMONTHS), dtype=np.uint8)
    SICK = np.zeros((N + 1, NMONTHS), dtype=np.uint8)
    TRIP = np.zeros((N + 1, NMONTHS), dtype=np.uint8)
    vac_rows, ent_rows, sick_rows, trip_rows = [], [], [], []
    bonus_rows, review_rows, et_rows, disc_rows, skill_rows = [], [], [], [], []
    month_w = [.7, .5, .5, .6, 1.0, 1.2, 2.0, 2.2, 1.2, .7, .5, .8]
    V_BASIC, V_ADD, V_STUDY, V_UNPAID, V_MAT, V_CHILD, V_KIDS = ref.vtype[0], ref.vtype[1], ref.vtype[2], ref.vtype[4], ref.vtype[5], ref.vtype[6], ref.vtype[7]
    vseq = [0]; sseq = [0]; bseq = [0]
    n_trainings = 120
    train_hours = [rng.choice((8, 16, 24, 40, 80)) for _ in range(n_trainings)]
    heads_by_dept = defaultdict(list)
    for x in emps:
        if x.role == 'head':
            heads_by_dept[x.head_dept].append((x.hire, x.term if x.term is not None else 99999999, x.id))
    id2emp = {x.id: x for x in emps}

    def assign_at(x, o):
        i = bisect.bisect_right([a[0] for a in x.assign], o) - 1
        return x.assign[max(i, 0)]

    def head_of(dept, o):
        for s, e, i in heads_by_dept.get(dept, ()):
            if s <= o <= e:
                return i
        return None

    def free(busy, s, e):
        for bs, be in busy:
            if bs <= e and be >= s:
                return False
        return True

    def split(U, k):
        if k == 1 or U < 10:
            return [U]
        if k == 2:
            a = rng.randint(max(7, U // 3), U - 3); return [a, U - a]
        if U < 13:
            a = rng.randint(max(7, U // 3), U - 3); return [a, U - a]
        a = rng.randint(max(7, U // 3), U - 6); rest = U - a; b = rng.randint(3, rest - 3); return [a, b, rest - b]

    def place(busy, y, length, w_lo, w_hi, uniform=False):
        for _ in range(25):
            if uniform:
                s = rng.randint(w_lo, max(w_lo, w_hi - length + 1))
            else:
                mo = wchoice(rng, list(zip(range(1, 13), month_w)))
                s = date(y, mo, rng.randint(1, 28)).toordinal()
            e = s + length - 1
            if s >= w_lo and e <= w_hi and year_of(e) == y and free(busy, s, e):
                return s, e
        return None

    for x in emps:
        last_o = x.term if x.term is not None else O_END
        busy = []
        fn = x.func0
        # special (non limit-counted) leaves first
        if x.gender == 'F':
            for y in range(year_of(x.hire), year_of(last_o) + 1):
                age = (date(y, 7, 1).toordinal() - x.birth) / 365.25
                if 21 <= age <= 39 and rng.random() < .03:
                    s = rng.randint(max(x.hire + 180, date(y, 1, 1).toordinal()), max(x.hire + 181, date(y, 12, 31).toordinal()))
                    e = s + 125
                    if e <= last_o and e <= O_END and free(busy, s, e):
                        busy.append((s, e)); vac_rows.append((x.id, V_MAT, s, e))
                        if rng.random() < .15:
                            s2 = e + 1; e2 = min(s2 + rng.randint(150, 540), last_o, O_END)
                            if e2 > s2 + 30:
                                busy.append((s2, e2)); vac_rows.append((x.id, V_CHILD, s2, e2))
        for y in range(year_of(x.hire), year_of(last_o) + 1):
            j1, d31 = date(y, 1, 1).toordinal(), date(y, 12, 31).toordinal()
            w_lo = max(j1, x.hire + (180 if y == year_of(x.hire) else 0)); w_hi = min(d31, last_o, O_END)
            # entitlements for every year of employment
            lim = 24
            ent_rows.append((x.id, y, V_BASIC, 24))
            a = assign_at(x, min(max(j1, x.hire), w_hi)); fa = DEPT_FUNC[a[1]]
            add_prod = (fa == 'prod'); has_kid = any((date(y, 7, 1).toordinal() - kb) / 365.25 < 15 and kb <= d31 for kb in x.kid_births)
            if add_prod:
                ent_rows.append((x.id, y, V_ADD, 7)); lim += 7
            if has_kid:
                ent_rows.append((x.id, y, V_KIDS, 10)); lim += 10
            if w_hi - w_lo < 20:
                continue
            # other leaves
            if rng.random() < .025:
                L = rng.randint(10, 30); r = place(busy, y, L, w_lo, w_hi)
                if r: busy.append(r); vac_rows.append((x.id, V_STUDY, r[0], r[1]))
            if rng.random() < .04:
                L = rng.randint(3, 15); r = place(busy, y, L, w_lo, w_hi, uniform=True)
                if r: busy.append(r); vac_rows.append((x.id, V_UNPAID, r[0], r[1]))
            # annual vacations
            frac = min(1.0, max(.3, rng.gauss(.85, .15)))
            emp_frac = min(1.0, (w_hi - max(j1, x.hire) + 1) / 365.0)
            pieces = []
            u_basic = int(round(24 * frac * emp_frac))
            if u_basic >= 3:
                k = wchoice(rng, [(1, .1), (2, .45), (3, .45)]) if u_basic >= 24 else (wchoice(rng, [(1, .4), (2, .6)]) if u_basic >= 14 else 1)
                pieces += [(V_BASIC, L) for L in split(u_basic, k)]
            if add_prod:
                u = int(round(7 * frac * emp_frac))
                if u >= 2: pieces.append((V_ADD, u))
            if has_kid:
                u = int(round(10 * frac * emp_frac))
                if u >= 2: pieces.append((V_KIDS, u))
            for vt, L in pieces:
                r = place(busy, y, L, w_lo, w_hi)
                if r is None:
                    r = place(busy, y, L, w_lo, w_hi, uniform=True)
                if r:
                    busy.append(r); vac_rows.append((x.id, vt, r[0], r[1]))
            # sick leaves
            n_sick = poisson(rng, .55 * (1.2 if fn == 'prod' else 1.0) * min(1.0, emp_frac + .1))
            for _ in range(int(n_sick)):
                L = int(min(max(rng.gammavariate(2.0, 3.0) + 2, 3), 30))
                for _t in range(6):
                    s = rng.randint(w_lo, max(w_lo, w_hi - L)); e = s + L - 1
                    if e <= w_hi and free(busy, s, e):
                        busy.append((s, e)); sseq[0] += 1
                        sick_rows.append((x.id, s, e, rng.choice(DIAGNOSES), "LN%08d" % sseq[0])); break
            # business trips
            n_trip = poisson(rng, TRIP_RATE[fn] * min(1.0, emp_frac + .1))
            for _ in range(int(n_trip)):
                L = rng.randint(2, 10)
                for _t in range(6):
                    s = rng.randint(w_lo, max(w_lo, w_hi - L)); e = s + L - 1
                    if e <= w_hi and free(busy, s, e):
                        busy.append((s, e))
                        cost = round(L * 2000 * DEFL[y] * rng.uniform(.7, 1.4), 2)
                        trip_rows.append((x.id, rng.choice(ref.cities)[0], rng.choice(TRIP_PURPOSES), s, e, cost)); break
            # trainings
            if rng.random() < .25:
                tid = rng.randint(1, n_trainings); L = max(1, train_hours[tid - 1] // 8)
                s = rng.randint(w_lo, max(w_lo, w_hi - L)); e = s + L - 1
                if e <= w_hi:
                    et_rows.append((tid, x.id, s, e, wchoice(rng, [('Passed', .85), ('Attended', .10), ('Failed', .05)])))
            # disciplinary action
            if rng.random() < .015:
                disc_rows.append((x.id, wchoice(rng, list(zip(ref.disc, (.35, .3, .3, .05)))), rng.randint(w_lo, w_hi), rng.choice(DISC_REASONS)))
            # performance review (completed years only)
            if y <= 2025 and (min(d31, last_o) - max(j1, x.hire)) >= 180:
                head = head_of(assign_at(x, min(d31, last_o))[1], min(d31, last_o))
                if head == x.id:
                    p = DEPT_PARENT.get(assign_at(x, min(d31, last_o))[1])
                    head = head_of(p, min(d31, last_o)) if p else None
                if head is not None and head != x.id:
                    sc = round(min(5.0, max(1.0, rng.gauss(3.7, .65))), 1)
                    review_rows.append((x.id, head, y, sc, REVIEW_COMMENTS[int(round(sc))]))
            # bonuses
            def sal_at(o):
                i = bisect.bisect_right(x.sal_starts, o) - 1
                return x.sal[max(i, 0)][1]
            def add_bonus(bt, o, mult):
                if w_lo <= o <= w_hi:
                    bseq[0] += 1
                    bonus_rows.append((x.id, ref.bonus[bt], o, round(sal_at(o) * mult, 2), "B%d" % bseq[0]))
            if rng.random() < .55: add_bonus(1, date(y, 12, rng.randint(18, 28)).toordinal(), rng.uniform(.3, 1.0))
            for q in (3, 6, 9, 12):
                if rng.random() < .22: add_bonus(0, date(y, q, rng.randint(24, 28)).toordinal(), rng.uniform(.15, .5))
            if rng.random() < .35: add_bonus(2, date(y, rng.choice((3, 12)), rng.randint(2, 6)).toordinal(), rng.uniform(.1, .3))
            if rng.random() < .08: add_bonus(3, rng.randint(w_lo, w_hi), rng.uniform(.3, .8))
            if rng.random() < .05: add_bonus(4, rng.randint(w_lo, w_hi), rng.uniform(.2, .6))
            tenure = y - year_of(x.hire)
            if tenure in (5, 10, 15, 20):
                hd = date.fromordinal(x.hire)
                add_bonus(5, date(y, hd.month, min(hd.day, 28)).toordinal(), 1.0)
        # skills
        groups = FUNC_SKILL_GROUPS[fn] + ['Мови', 'Менеджмент', 'Інше']
        pool = [sid for sid, g in ref.skills if g in groups]
        if pool:
            for sid in rng.sample(pool, min(len(pool), rng.randint(2, 6))):
                skill_rows.append((x.id, sid, wchoice(rng, [(1, .1), (2, .25), (3, .35), (4, .22), (5, .08)])))
    # vacations: add rows sorted per employee; the busy-list checks guarantee no overlaps
    vac_rows.sort(key=lambda r: (r[0], r[2]))
    for r in vac_rows:
        add_event_days(VAC, r[0], r[2], r[3])
    for r in sick_rows:
        add_event_days(SICK, r[0], r[1], r[2])
    for r in trip_rows:
        add_event_days(TRIP, r[0], r[3], r[4])
    log("events: vacations %d, sick %d, trips %d, bonuses %d, reviews %d, trainings %d" %
        (len(vac_rows), len(sick_rows), len(trip_rows), len(bonus_rows), len(review_rows), len(et_rows)))

    # ---- recruitment ----
    vacancies, candidates, applications = [], [], []
    cand_people = []
    n_other = 75000 if N > 5000 else max(2000, N * 3)
    for _ in range(n_other):
        g = 'M' if rng.random() < .5 else 'F'
        f, _m, l = person(rng, g)
        cand_people.append((l, f, rng.randint(O0 - 365 * 55, O0 - 365 * 20), "%s.%s%d@mail.ua" % (translit(f), translit(l), rng.randint(1, 9999)),
                            "+380%s%07d" % (rng.choice(OPERATORS), rng.randint(1000000, 9999999))))
    cid = 0
    for x in emps:
        cid += 1
        candidates.append((cid, x.last, x.first, x.birth, "%s.%s%d@mail.ua" % (translit(x.first), translit(x.last), x.id), "+380%s%07d" % (rng.choice(OPERATORS), rng.randint(1000000, 9999999))))
    for i, p in enumerate(cand_people):
        candidates.append((N + i + 1,) + p)
    vid = 0
    for x in emps:
        if x.hire < date(2007, 6, 30).toordinal():
            continue
        vid += 1
        a0 = x.assign[0]
        opened = x.hire - rng.randint(20, 70)
        pos0 = ref.pos_id[a0[2]]; s0 = x.sal[0][1]
        vacancies.append((vid, pos0, ref.dept_id[a0[1]], opened, x.hire, round(s0 * .9, 2), round(s0 * 1.15, 2), 'Closed'))
        applications.append((vid, x.id, min(x.hire - 1, opened + rng.randint(5, 25)), 'Hired', x.id))
        for ci in rng.sample(range(N + 1, N + n_other + 1), rng.randint(2, 8)):
            stage = wchoice(rng, [('Rejected', .75), ('Interview', .1), ('Screening', .08), ('Offer', .07)])
            applications.append((vid, ci, min(x.hire - 1, opened + rng.randint(2, 40)), stage, None))
    # a few cancelled and open vacancies
    for _ in range(int(vid * .06)):
        vid += 1
        d = rng.choice(all_depts); t = pick_title(d, rng); gr = ref.grade_rng[ref.pos_grade[t]]
        o = rng.randint(O0 + 200, O_END - 100)
        vacancies.append((vid, ref.pos_id[t], ref.dept_id[d], o, o + rng.randint(20, 90), round(gr[0] * DEFL[year_of(o)], 2), round(gr[1] * DEFL[year_of(o)], 2), 'Cancelled'))
    for _ in range(150):
        vid += 1
        d = wchoice(rng, dept_items); t = pick_title(d, rng); gr = ref.grade_rng[ref.pos_grade[t]]
        vacancies.append((vid, ref.pos_id[t], ref.dept_id[d], O_END - rng.randint(1, 60), None, gr[0], gr[1], 'Open'))
    log("recruitment: vacancies %d, candidates %d, applications %d" % (len(vacancies), len(candidates), len(applications)))

    data = dict(emps=emps, contracts=contracts, vac=vac_rows, ent=ent_rows, sick=sick_rows, trip=trip_rows, bonus=bonus_rows,
                review=review_rows, training=et_rows, disc=disc_rows, skill=skill_rows, vacancies=vacancies,
                candidates=candidates, applications=applications, VAC=VAC, SICK=SICK, TRIP=TRIP, n_trainings=n_trainings,
                train_hours=train_hours, taxids=taxids, heads_by_dept=heads_by_dept, rng=rng, nprng=nprng)
    return data


# ----------------------------------------------------------------------------------------------
# Row builders (convert objects to table rows; dates are ordinals converted by `dt`)
# ----------------------------------------------------------------------------------------------
def dt(o):
    return None if o is None else date.fromordinal(o)


def build_tables(ref: Reference, data, seed: int):
    rng = random.Random(seed + 1)
    emps = data['emps']; T = {}
    kid_name = lambda x: (rng.choice(FM if rng.random() < .5 else FF), x.last)
    T['Employee'] = []
    T['EmployeeEducation'] = []
    T['Dependent'] = []
    for x in emps:
        email = "%s.%s%d@company.ua" % (translit(x.first)[:1] or 'x', translit(x.last), x.id)
        mar = ref.marital[1] if x.married else ref.marital[rng.choice((0, 0, 0, 2))]
        T['Employee'].append((x.id, "%06d" % x.id, x.last, x.first, x.mid, dt(x.birth), x.gender, "%010d" % data['taxids'][x.id - 1],
                              ''.join(rng.choice(PASSPORT_LETTERS) for _ in range(2)) + "%06d" % rng.randint(0, 999999), mar, x.educ, x.city,
                              "вул. %s, %d, кв. %d" % (rng.choice(STREETS), rng.randint(1, 150), rng.randint(1, 200)),
                              "+380%s%07d" % (rng.choice(OPERATORS), rng.randint(1000000, 9999999)), email, dt(x.hire), dt(x.term),
                              None if x.term is None else ref.treason[x.treason]))
        lvl_idx = ref.educ.index(x.educ)
        if lvl_idx == 0:
            T['EmployeeEducation'].append((x.id, x.educ, "Загальноосвітня школа № %d" % rng.randint(1, 120), None, year_of(x.birth + 6209), None))
        else:
            ey = year_of(x.birth) + rng.randint(21, 25)
            ey = min(ey, year_of(x.hire))
            T['EmployeeEducation'].append((x.id, x.educ, rng.choice(INSTITUTIONS), rng.choice(SPECIALTIES), ey, "%s %06d" % (rng.choice(('ДК', 'КВ', 'ВР')), rng.randint(0, 999999))))
            if lvl_idx >= 4 and rng.random() < .3:
                T['EmployeeEducation'].append((x.id, ref.educ[max(lvl_idx - 1, 3)], rng.choice(INSTITUTIONS), rng.choice(SPECIALTIES), max(year_of(x.birth) + 18, ey - 2), None))
        for kb in x.kid_births:
            f = rng.choice(FM if rng.random() < .5 else FF)
            T['Dependent'].append((x.id, "%s %s" % (x.last, f), 'Дитина', dt(kb)))
        if x.married:
            sp = rng.choice(FF if x.gender == 'M' else FM)
            T['Dependent'].append((x.id, "%s %s" % (x.last, sp), 'Подружжя', dt(x.birth + rng.randint(-6 * 365, 6 * 365))))
    T['Contract'] = [(a, ref.ctype[b], c, dt(d), dt(e), f) for a, b, c, d, e, f in data['contracts']]

    # position and salary history
    ph, sh, dh = [], [], []
    for x in emps:
        last_o = x.term
        n = len(x.assign)
        for i, (s, d, t, reason) in enumerate(x.assign):
            e = (x.assign[i + 1][0] - 1) if i + 1 < n else last_o
            ph.append((x.id, ref.pos_id[t], ref.dept_id[d], dt(s), dt(e), "HR-%02d-%d" % (year_of(s) % 100, x.id), reason))
        m = len(x.sal)
        for i, (s, amount, reason) in enumerate(x.sal):
            e = (x.sal[i + 1][0] - 1) if i + 1 < m else last_o
            sh.append((x.id, dt(s), dt(e), amount, reason, "HR-%02d-%d" % (year_of(s) % 100, x.id)))
        if x.role == 'head':
            dh.append((ref.dept_id[x.head_dept], x.id, dt(x.hire), dt(x.term)))
    T['PositionHistory'], T['SalaryHistory'], T['DepartmentHead'] = ph, sh, dh

    # vacations
    vac = []
    for i, (e, vt, s, en) in enumerate(data['vac'], start=1):
        vac.append((e, vt, dt(s), dt(en), "V%d-%02d" % (i, year_of(s) % 100), dt(max(s - rng.randint(7, 14), emps[e - 1].hire)), 'Taken'))
    T['Vacation'] = vac
    T['VacationEntitlement'] = list(data['ent'])
    T['SickLeave'] = [(e, dt(s), dt(en), dg, cn) for e, s, en, dg, cn in data['sick']]
    T['BusinessTrip'] = [(e, c, p, dt(s), dt(en), cost) for e, c, p, s, en, cost in data['trip']]
    T['Bonus'] = [(e, bt, dt(o), a, on) for e, bt, o, a, on in data['bonus']]
    T['PerformanceReview'] = list(data['review'])
    T['EmployeeTraining'] = []
    seen = set()
    for tid, e, s, en, res in data['training']:
        if (tid, e, s) in seen: continue
        seen.add((tid, e, s))
        T['EmployeeTraining'].append((tid, e, dt(s), dt(en), res, ("CERT-%d-%d" % (tid, e)) if res == 'Passed' else None))
    T['DisciplinaryAction'] = [(e, t, dt(o), "D%d-%d" % (e, o % 1000), r) for e, t, o, r in data['disc']]
    T['EmployeeSkill'] = list(data['skill'])
    T['Training'] = []
    for i in range(1, data['n_trainings'] + 1):
        h = data['train_hours'][i - 1]
        T['Training'].append((i, "%s: %s" % (TRAINING_TOPICS[(i - 1) % len(TRAINING_TOPICS)], TRAINING_LEVELS[(i - 1) // len(TRAINING_TOPICS) % 3]),
                              TRAINING_PROVIDERS[i % len(TRAINING_PROVIDERS)], h, round(h * rng.uniform(80, 250), 2)))
    T['Vacancy'] = [(v, p, d, dt(o), dt(c), a, b, s) for v, p, d, o, c, a, b, s in data['vacancies']]
    T['Candidate'] = [(i, l, f, dt(b), em, ph_) for i, l, f, b, em, ph_ in data['candidates']]
    T['Application'] = [(v, c, dt(o), st, h) for v, c, o, st, h in data['applications']]
    return T


# ----------------------------------------------------------------------------------------------
# Python-side validation (mirrors hr.usp_CheckBusinessRules and the table constraints)
# ----------------------------------------------------------------------------------------------
def _overlaps(keys, starts, ends):
    keys = np.asarray(keys); starts = np.asarray(starts); ends = np.asarray(ends)
    o = np.lexsort((starts, keys))
    k, s, e = keys[o], starts[o], ends[o]
    return int(((k[1:] == k[:-1]) & (s[1:] <= e[:-1])).sum())


def validate(ref, data, T):
    BIG = date(9999, 12, 31)
    res = []
    emps = data['emps']
    ph = T['PositionHistory']; sh = T['SalaryHistory']; vac = T['Vacation']; dh = T['DepartmentHead']
    res.append(('BR7 overlapping positions', _overlaps([r[0] for r in ph], [r[3].toordinal() for r in ph], [(r[4] or BIG).toordinal() for r in ph])))
    res.append(('BR8a overlapping salaries', _overlaps([r[0] for r in sh], [r[1].toordinal() for r in sh], [(r[2] or BIG).toordinal() for r in sh])))
    res.append(('BR9 overlapping vacations', _overlaps([r[0] for r in vac], [r[2].toordinal() for r in vac], [r[3].toordinal() for r in vac])))
    res.append(('BR11 overlapping heads', _overlaps([r[0] for r in dh], [r[2].toordinal() for r in dh], [(r[3] or BIG).toordinal() for r in dh])))
    # period sanity
    bad = sum(1 for r in ph if r[4] and r[4] < r[3]) + sum(1 for r in sh if r[2] and r[2] < r[1]) + sum(1 for r in vac if r[3] < r[2])
    res.append(('periods end < start', bad))
    # BR10 limit
    ent = defaultdict(int)
    for e, y, vt, d in T['VacationEntitlement']:
        ent[(e, y)] += d
    used = defaultdict(int); cross = 0
    counted = {ref.vtype[0], ref.vtype[1], ref.vtype[7]}
    for r in vac:
        if r[1] in counted:
            used[(r[0], r[2].year)] += (r[3] - r[2]).days + 1
            cross += r[2].year != r[3].year
    res.append(('BR10 yearly limit exceeded', sum(1 for k, u in used.items() if u > ent.get(k, 24))))
    res.append(('counted vacations crossing a year', cross))
    # vacations inside employment
    emp_by_id = {x.id: x for x in emps}
    out = sum(1 for r in vac if r[2].toordinal() < emp_by_id[r[0]].hire or (emp_by_id[r[0]].term is not None and r[3].toordinal() > emp_by_id[r[0]].term))
    res.append(('vacations outside employment', out))
    # current salary inside grade range and DQ
    cur_pos = {r[0]: r for r in ph if r[4] is None}
    pos_grade_by_id = {ref.pos_id[t]: g for t, g in ref.pos_grade.items()}
    badr = 0
    for r in sh:
        if r[2] is None:
            p = cur_pos.get(r[0])
            lo, hi = ref.grade_rng[pos_grade_by_id[p[1]]]
            if not (lo <= r[3] <= hi): badr += 1
    res.append(('BR8b current salary outside grade', badr))
    act = [x for x in emps if x.term is None]
    cur_sal = {r[0] for r in sh if r[2] is None}
    res.append(('DQ1 active without position', sum(1 for x in act if x.id not in cur_pos)))
    res.append(('DQ2 active without salary', sum(1 for x in act if x.id not in cur_sal)))
    res.append(('DQ3 terminated with open periods', sum(1 for x in emps if x.term is not None and (x.id in cur_pos or x.id in cur_sal))))
    res.append(('DQ4 first assignment != hire date', sum(1 for x in emps if x.assign[0][0] != x.hire)))
    res.append(('hire/age rule (>=16)', sum(1 for x in emps if (x.hire - x.birth) / 365.25 < 16)))
    res.append(('unique email/tabnumber/taxid dup', len(emps) - len({r[14] for r in T['Employee']}) + len(emps) - len({r[1] for r in T['Employee']}) + len(emps) - len({r[7] for r in T['Employee']})))
    cu = len(T['Contract']) - len({r[2] for r in T['Contract']})
    res.append(('duplicate contract numbers', cu))
    return res


# ----------------------------------------------------------------------------------------------
# Timesheet (numpy, chunked)
# ----------------------------------------------------------------------------------------------
def timesheet_chunks(data, seed, chunk=100000):
    emps = data['emps']; N = len(emps)
    nprng = np.random.default_rng(seed + 7)
    hire = np.array([x.hire for x in emps], dtype=np.int64)
    last = np.array([x.term if x.term is not None else O_END for x in emps], dtype=np.int64)
    wrate = np.array([x.workrate for x in emps]); ot_mean = np.array([OT_MEAN[x.func0] for x in emps])
    ord2m = np.array(ORD2M); cum0 = np.array(CUM0, dtype=np.int64)
    mstart = np.array(MSTART, dtype=np.int64); mend = np.array(MEND, dtype=np.int64)
    m0 = ord2m[hire - O0]; m1 = ord2m[last - O0]
    lengths = (m1 - m0 + 1).astype(np.int64)
    total = int(lengths.sum())
    idx = np.repeat(np.arange(N), lengths)
    offs = np.cumsum(lengths) - lengths
    m = np.arange(total) - np.repeat(offs, lengths) + np.repeat(m0, lengths)
    s_o = np.maximum(mstart[m], hire[idx]); e_o = np.minimum(mend[m], last[idx])
    planned = (cum0[e_o - O0 + 1] - cum0[s_o - O0]).astype(np.int64)
    rows = idx + 1
    vac = data['VAC'][rows, m].astype(np.int64); sick = data['SICK'][rows, m].astype(np.int64); trip = data['TRIP'][rows, m].astype(np.int64)
    rest = np.maximum(planned - vac - sick - trip, 0)
    ab = np.where(nprng.random(total) < .006, nprng.integers(1, 3, total), 0)
    ab = np.minimum(ab, rest)
    worked = rest - ab
    ot = np.minimum(nprng.poisson(ot_mean[idx]), 40) * (worked > 0)
    hours = np.round(worked * 8 * wrate[idx] + ot, 2)
    yr = 2007 + m // 12; mo = m % 12 + 1
    cols = [rows, yr, mo, planned, worked, hours, ot.astype(float), vac, sick, trip, ab]
    for i in range(0, total, chunk):
        yield list(zip(*[c[i:i + chunk].tolist() for c in cols]))
    data['timesheet_rows'] = total


def timesheet_count(data):
    emps = data['emps']
    hire = np.array([x.hire for x in emps]); last = np.array([x.term if x.term is not None else O_END for x in emps])
    ord2m = np.array(ORD2M)
    return int((ord2m[last - O0] - ord2m[hire - O0] + 1).sum())


# ----------------------------------------------------------------------------------------------
# Database part
# ----------------------------------------------------------------------------------------------
def split_batches(text: str):
    return [b.strip() for b in re.split(r'^\s*GO\s*$', text, flags=re.M | re.I) if b.strip()]


def run_sql_file(cur, conn, path, show=True):
    with open(path, encoding='utf-8-sig') as f:
        batches = split_batches(f.read())
    for b in batches:
        cur.execute(b)
        while True:
            if show and cur.description:
                cols = [c[0] for c in cur.description]
                rows = cur.fetchall()
                print("   | " + " | ".join(cols))
                for r in rows[:40]:
                    print("   | " + " | ".join("" if v is None else str(v) for v in r))
            if not cur.nextset():
                break
        conn.commit()


def insert_rows(cur, conn, table, cols, rows, batch=20000, identity=False):
    t0 = time.time()
    if identity:
        cur.execute("SET IDENTITY_INSERT %s ON" % table)
    sql = "INSERT INTO %s (%s) VALUES (%s)" % (table, ",".join(cols), ",".join("?" * len(cols)))
    n = 0
    chunks = rows if hasattr(rows, '__next__') else (rows[i:i + batch] for i in range(0, len(rows), batch))
    for ch in chunks:
        cur.executemany(sql, ch); n += len(ch)
    if identity:
        cur.execute("SET IDENTITY_INSERT %s OFF" % table)
    conn.commit()
    print("   %-28s %9d rows  %5.1fs" % (table, n, time.time() - t0), flush=True)


def load(cur, conn, ref, data, T, sql_dir, seed):
    cur.fast_executemany = True
    cur.execute("EXEC sys.sp_set_session_context @key=N'SkipRules', @value=1")
    print(">> disabling non-clustered indexes for fast load")
    run_sql_file(cur, conn, os.path.join(sql_dir, 'PRE_LOAD.sql'), show=False)
    ins = lambda *a, **k: insert_rows(cur, conn, *a, **k)
    ins('hr.Employee', ['EmployeeID', 'TabNumber', 'LastName', 'FirstName', 'MiddleName', 'BirthDate', 'Gender', 'TaxID', 'PassportNo',
                        'MaritalStatusID', 'EducationLevelID', 'CityID', 'Address', 'Phone', 'Email', 'HireDate', 'TerminationDate',
                        'TerminationReasonID'], T['Employee'], identity=True)
    ins('hr.EmployeeEducation', ['EmployeeID', 'EducationLevelID', 'Institution', 'Specialty', 'GraduationYear', 'DiplomaNo'], T['EmployeeEducation'])
    ins('hr.Dependent', ['EmployeeID', 'FullName', 'Relation', 'BirthDate'], T['Dependent'])
    ins('hr.Contract', ['EmployeeID', 'ContractTypeID', 'ContractNo', 'StartDate', 'EndDate', 'WorkRate'], T['Contract'])
    ins('hr.PositionHistory', ['EmployeeID', 'PositionID', 'DepartmentID', 'StartDate', 'EndDate', 'OrderNumber', 'ChangeReasonID'], T['PositionHistory'])
    ins('hr.SalaryHistory', ['EmployeeID', 'EffectiveFrom', 'EffectiveTo', 'Salary', 'ChangeReasonID', 'OrderNumber'], T['SalaryHistory'])
    ins('hr.DepartmentHead', ['DepartmentID', 'EmployeeID', 'StartDate', 'EndDate'], T['DepartmentHead'])
    ins('hr.VacationEntitlement', ['EmployeeID', 'EntitlementYear', 'VacationTypeID', 'EntitledDays'], T['VacationEntitlement'])
    ins('hr.Vacation', ['EmployeeID', 'VacationTypeID', 'StartDate', 'EndDate', 'OrderNumber', 'OrderDate', 'Status'], T['Vacation'])
    ins('hr.SickLeave', ['EmployeeID', 'StartDate', 'EndDate', 'DiagnosisCode', 'CertificateNo'], T['SickLeave'])
    ins('hr.BusinessTrip', ['EmployeeID', 'DestinationCityID', 'Purpose', 'StartDate', 'EndDate', 'Cost'], T['BusinessTrip'])
    ins('hr.Timesheet', ['EmployeeID', 'PeriodYear', 'PeriodMonth', 'PlannedWorkDays', 'WorkedDays', 'WorkedHours', 'OvertimeHours',
                         'VacationDays', 'SickDays', 'TripDays', 'AbsentDays'], timesheet_chunks(data, seed))
    ins('hr.Bonus', ['EmployeeID', 'BonusTypeID', 'BonusDate', 'Amount', 'OrderNumber'], T['Bonus'])
    ins('hr.PerformanceReview', ['EmployeeID', 'ReviewerEmployeeID', 'ReviewYear', 'Score', 'Comment'], T['PerformanceReview'])
    ins('hr.Training', ['TrainingID', 'Title', 'Provider', 'DurationHours', 'Cost'], T['Training'], identity=True)
    ins('hr.EmployeeTraining', ['TrainingID', 'EmployeeID', 'StartDate', 'EndDate', 'Result', 'CertificateNo'], T['EmployeeTraining'])
    ins('hr.DisciplinaryAction', ['EmployeeID', 'DisciplinaryTypeID', 'ActionDate', 'OrderNumber', 'Reason'], T['DisciplinaryAction'])
    ins('hr.EmployeeSkill', ['EmployeeID', 'SkillID', 'SkillLevel'], T['EmployeeSkill'])
    ins('rec.Vacancy', ['VacancyID', 'PositionID', 'DepartmentID', 'OpenDate', 'CloseDate', 'SalaryFrom', 'SalaryTo', 'Status'], T['Vacancy'], identity=True)
    ins('rec.Candidate', ['CandidateID', 'LastName', 'FirstName', 'BirthDate', 'Email', 'Phone'], T['Candidate'], identity=True)
    ins('rec.Application', ['VacancyID', 'CandidateID', 'ApplicationDate', 'Stage', 'HiredEmployeeID'], T['Application'])
    print(">> rebuilding indexes, updating statistics, checking business rules")
    run_sql_file(cur, conn, os.path.join(sql_dir, 'POST_LOAD.sql'))


def connect(args):
    import pyodbc
    cs = "DRIVER={%s};SERVER=%s;DATABASE=%s;TrustServerCertificate=yes;" % (args.driver, args.server, args.database)
    cs += ("UID=%s;PWD=%s;" % (args.user, args.password)) if args.user else "Trusted_Connection=yes;"
    return pyodbc.connect(cs, autocommit=False, timeout=30)


def main():
    ap = argparse.ArgumentParser(description="HR_OLTP data generator")
    ap.add_argument('--server', default=r'LAPTOP-K6GUM27V\LOCALHOST')
    ap.add_argument('--database', default='HR_OLTP')
    ap.add_argument('--driver', default='ODBC Driver 17 for SQL Server')
    ap.add_argument('--user'); ap.add_argument('--password')
    ap.add_argument('--employees', type=int, default=36000, help='total number of employees (heads included)')
    ap.add_argument('--seed', type=int, default=2026)
    ap.add_argument('--attrition', type=float, default=0.6, help='scale of yearly attrition (1.0 = base model)')
    ap.add_argument('--dry-run', action='store_true', help='generate and validate in memory, do not touch the database')
    ap.add_argument('--reset', action='store_true', help='run SQL/RESET_DATA.sql before loading')
    args = ap.parse_args()
    HAZ_SCALE[0] = args.attrition
    sql_dir = os.path.join(os.path.dirname(os.path.abspath(__file__)), 'SQL')

    cur = conn = None
    if args.dry_run:
        ref = reference_offline()
    else:
        conn = connect(args); cur = conn.cursor()
        ref = reference_from_db(cur)
    check_reference(ref)

    if not args.dry_run:
        cur.execute("SELECT COUNT(*) FROM hr.Employee")
        if cur.fetchone()[0] > 0 and not args.reset:
            sys.exit("hr.Employee is not empty. Run again with --reset to wipe the data tables first.")
        if args.reset:
            print(">> resetting data tables"); run_sql_file(cur, conn, os.path.join(sql_dir, 'RESET_DATA.sql'), show=False)

    t0 = time.time()
    data = generate(ref, args.employees, args.seed)
    T = build_tables(ref, data, args.seed)
    n_ts = timesheet_count(data)
    print("\n=== rows to load ===")
    for k, v in T.items():
        print("  %-22s %9d" % (k, len(v)))
    print("  %-22s %9d" % ('Timesheet', n_ts))
    print("\n=== validation ===")
    res = validate(ref, data, T)
    ok = True
    for name, n in res:
        flag = 'OK ' if n == 0 else 'BAD'
        ok &= (n == 0)
        print("  [%s] %-40s %d" % (flag, name, n))
    print("generation + validation: %.1fs" % (time.time() - t0))
    if not ok:
        sys.exit("Validation failed - nothing was loaded.")
    if args.dry_run:
        print("Dry run finished: data is consistent. Nothing was written to the database.")
        return
    load(cur, conn, ref, data, T, sql_dir, args.seed)
    print("\nDONE. Next: run SQL/VERIFY_DATA.sql in SSMS, then SQL/BACKUP_DATABASE.sql.")


if __name__ == '__main__':
    main()
