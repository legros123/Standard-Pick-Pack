Attribute VB_Name = "Module5"
Option Explicit
'===============================================================================
'  IMPORT DES ERREURS DECELEES  -  historique du poste de rejet (CSV)
'
'  Source unique : Rejets_historique.csv, exporte par le poste de rejet.
'  Le fichier est cumulatif (toutes les journees depuis le debut) : on relit
'  tout a chaque import, sans jamais creer de doublon.
'
'  Chemin du fichier : PARAMETRES!B101. Vide ou introuvable : la macro le
'  demande une fois, puis le retient. Pour changer de fichier : vider B101.
'
'  Colonnes lues par leur libelle (ordre libre, separateur ; ou ,) :
'     Date | Heure | Contenant | Type | Ref | Emplacement | Operateur |
'     Matricule | Commentaire | ID
'
'  Regles :
'   - Operateur reconnu par son matricule, sinon par son nom (registre
'     OPERATEURS + alias de l'onglet IMPORT). Inconnu = ligne ignoree, listee.
'   - Commentaire contenant "NE PAS NOTER" : ligne non imputee (comptee).
'   - Types : Reference -> ERREUR REF ; Quantite + -> QTE + ; Quantite - et
'     Manquante -> QTE - ; Orientation -> ORIENTATION ; autres -> NON PRECISE.
'   - Chaque journee presente dans le CSV remplace la meme journee du journal
'     ERREURS (purge puis reecriture) : relancer l'import ne double rien.
'   - Les journees venues des anciens fichiers mensuels (jusqu'au 30/10/2026)
'     sont gardees. Pour que le CSV les remplace a partir d'une date :
'     saisir cette date en PARAMETRES!B103.
'
'  01/12/2026 : remplace la lecture des fichiers mensuels (un onglet par jour).
'===============================================================================

Private Const FEUIL_PARAM As String = "PARAMETRES"
Private Const CEL_CHEMIN As String = "B101"
Private Const CEL_BASCULE As String = "B103"
Private Const MOT_EXCLU As String = "NE PAS NOTER"
Private Const PREFIXE_SOURCE As String = "REJETS"     ' colonne SOURCE des lignes issues du CSV
Private Const LIG_ENTETE As Long = 4                   ' en-tete du journal ERREURS
Private Const LIG_DEB As Long = 5                      ' premiere ligne de donnees

' index des colonnes du CSV (-1 = absente)
Private ixDate As Long, ixHeure As Long, ixCont As Long, ixType As Long, ixRef As Long
Private ixEmpl As Long, ixOp As Long, ixMat As Long, ixCom As Long, ixId As Long


Public Sub PP_ImporterErreurs()

    Dim chemin As String, texte As String, sep As String
    Dim lignesCsv As Variant, champs As Variant
    Dim wsE As Worksheet
    Dim dMat As Object, dNoms As Object, dAlias As Object
    Dim dJours As Object, dGardees As Object, dIgn As Object, dTypes As Object
    Dim dIds As Object, dMois As Object
    Dim lignes As Collection
    Dim i As Long, iEnt As Long, d As Long, limite As Long, dMin As Long, dMax As Long
    Dim nbLues As Long, nbExclu As Long, nbDateKO As Long, nbIgn As Long
    Dim nbTech As Long, nbDbl As Long, nbGard As Long
    Dim cible As String, typ As String, det As String, refPrep As String, cleIgn As String
    Dim idLigne As String, comLigne As String, msg As String, k As Variant
    Dim calcAvant As XlCalculation

    calcAvant = Application.Calculation
    On Error GoTo KO

    '--- 1. fichier source
    chemin = PP_CheminRejets()
    If chemin = "" Then Exit Sub

    texte = PP_LireTexteUtf8(chemin)
    If Len(texte) = 0 Then
        MsgBox "Impossible de lire le fichier :" & vbCrLf & chemin & vbCrLf & vbCrLf & _
               "S'il est ouvert sur le poste de rejet, le fermer puis relancer.", _
               vbExclamation, "Suivi Pick & Pack"
        Exit Sub
    End If
    If AscW(Left$(texte, 1)) = &HFEFF Then texte = Mid$(texte, 2)      ' BOM UTF-8
    lignesCsv = Split(Replace(Replace(texte, vbCrLf, vbLf), vbCr, vbLf), vbLf)

    '--- 2. en-tete et colonnes
    iEnt = -1
    For i = LBound(lignesCsv) To UBound(lignesCsv)
        If Len(Trim$(lignesCsv(i))) > 0 Then iEnt = i: Exit For
    Next i
    If iEnt < 0 Then
        MsgBox "Le fichier est vide :" & vbCrLf & chemin, vbExclamation, "Suivi Pick & Pack"
        Exit Sub
    End If
    If InStr(lignesCsv(iEnt), ";") > 0 Then sep = ";" Else sep = ","
    If Not PP_ReperColonnes(PP_ChampsCsv(CStr(lignesCsv(iEnt)), sep)) Then
        MsgBox "En-tete non reconnu dans :" & vbCrLf & chemin & vbCrLf & vbCrLf & _
               "Colonnes obligatoires : Date, Type, et Matricule ou Operateur.", _
               vbExclamation, "Suivi Pick & Pack"
        Exit Sub
    End If

    Application.ScreenUpdating = False
    Application.Calculation = xlCalculationManual

    Set wsE = ThisWorkbook.Worksheets("ERREURS")
    PP_PreparerJournal wsE, LIG_ENTETE

    '--- 3. journees a ne pas toucher (anciens fichiers mensuels)
    limite = PP_LimiteMensuels(wsE)

    Set dMat = PP_DicoMatricules()
    Set dNoms = PP_DicoNoms()
    Set dAlias = PP_DicoAlias()
    Set dJours = CreateObject("Scripting.Dictionary")
    Set dGardees = CreateObject("Scripting.Dictionary")
    Set dIgn = CreateObject("Scripting.Dictionary")
    Set dTypes = CreateObject("Scripting.Dictionary")
    Set dIds = CreateObject("Scripting.Dictionary")
    Set dMois = CreateObject("Scripting.Dictionary")
    Set lignes = New Collection

    '--- 4. lecture des erreurs
    For i = iEnt + 1 To UBound(lignesCsv)
        If Len(Trim$(lignesCsv(i))) > 0 Then
            champs = PP_ChampsCsv(CStr(lignesCsv(i)), sep)
            nbLues = nbLues + 1
            d = PP_DateCsv(PP_Champ(champs, ixDate))

            If d = 0 Then
                nbDateKO = nbDateKO + 1
            ElseIf d < limite Then
                nbGard = nbGard + 1
                If Not dGardees.Exists(d) Then dGardees.Add d, 1
            Else
                If Not dJours.Exists(d) Then dJours.Add d, 1
                If dMin = 0 Or d < dMin Then dMin = d
                If d > dMax Then dMax = d

                idLigne = PP_Champ(champs, ixId)
                comLigne = PP_Champ(champs, ixCom)

                If idLigne <> "" And dIds.Exists(idLigne) Then
                    nbDbl = nbDbl + 1
                ElseIf InStr(1, PP_Norm(comLigne), MOT_EXCLU, vbTextCompare) > 0 Then
                    nbExclu = nbExclu + 1
                Else
                    If idLigne <> "" Then dIds.Add idLigne, 1
                    cible = PP_OperateurRejet(PP_Champ(champs, ixMat), PP_Champ(champs, ixOp), _
                                              dMat, dNoms, dAlias)
                    If cible = "#IGNORER" Then
                        nbTech = nbTech + 1
                    ElseIf cible = "" Then
                        nbIgn = nbIgn + 1
                        cleIgn = Trim$(PP_Champ(champs, ixMat) & " " & PP_Champ(champs, ixOp))
                        If cleIgn = "" Then cleIgn = "(operateur vide)"
                        If dIgn.Exists(cleIgn) Then dIgn(cleIgn) = dIgn(cleIgn) + 1 Else dIgn.Add cleIgn, 1
                    Else
                        PP_TypeRejet PP_Champ(champs, ixType), comLigne, dTypes, typ, det, refPrep
                        lignes.Add Array(CDbl(d), cible, typ, det, _
                                         PP_Champ(champs, ixEmpl), _
                                         PP_Champ(champs, ixRef), _
                                         refPrep, _
                                         PP_CommentaireRejet(PP_Champ(champs, ixCont), PP_Champ(champs, ixHeure)), _
                                         PREFIXE_SOURCE & " / " & IIf(idLigne = "", "ligne " & (i + 1), idLigne))
                        k = Format$(CDate(d), "mm/yyyy")
                        If dMois.Exists(k) Then dMois(k) = dMois(k) + 1 Else dMois.Add k, 1
                    End If
                End If
            End If
        End If
    Next i

    If dJours.Count = 0 Then
        Application.Calculation = calcAvant
        Application.ScreenUpdating = True
        MsgBox "Aucune journee a importer dans :" & vbCrLf & chemin & vbCrLf & vbCrLf & _
               "Lignes lues : " & nbLues & vbCrLf & _
               "Journees gardees (anciens fichiers mensuels) : " & dGardees.Count, _
               vbExclamation, "Suivi Pick & Pack"
        Exit Sub
    End If

    '--- 5. ecriture : purge des journees du CSV puis reecriture
    PP_PurgerJournees wsE, dJours
    PP_EcrireErreurs wsE, lignes

    ThisWorkbook.Worksheets("PROD").Calculate
    Application.Calculation = calcAvant
    Application.Calculate
    Application.ScreenUpdating = True

    '--- 6. compte rendu
    msg = "Fichier                     : " & PP_NomCourt(chemin) & vbCrLf & _
          "Periode importee            : " & Format$(CDate(dMin), "dd/mm/yyyy") & " au " & _
                                             Format$(CDate(dMax), "dd/mm/yyyy") & vbCrLf & _
          "Journees remplacees         : " & dJours.Count & vbCrLf & _
          "Lignes lues dans le fichier : " & nbLues & vbCrLf & _
          "Erreurs imputees            : " & lignes.Count & vbCrLf
    For Each k In dMois.Keys
        msg = msg & "      dont " & k & "          : " & dMois(k) & vbCrLf
    Next k
    msg = msg & "Non notees (" & MOT_EXCLU & ")  : " & nbExclu & vbCrLf
    If nbGard > 0 Then
        msg = msg & "Gardees du fichier mensuel  : " & dGardees.Count & " journee(s) avant le " & _
              Format$(CDate(limite), "dd/mm/yyyy") & " (" & nbGard & " lignes du CSV non lues)" & vbCrLf
    End If
    If nbDbl > 0 Then msg = msg & "Doublons d'ID ignores       : " & nbDbl & vbCrLf
    If nbTech > 0 Then msg = msg & "Comptes #IGNORER            : " & nbTech & vbCrLf
    If nbDateKO > 0 Then msg = msg & "Dates illisibles (ignorees) : " & nbDateKO & vbCrLf

    If dIgn.Count > 0 Then
        msg = msg & vbCrLf & "OPERATEURS INCONNUS (" & nbIgn & " erreur(s) non imputee(s)) :" & vbCrLf
        For Each k In dIgn.Keys
            msg = msg & "   - " & k & "   (" & dIgn(k) & ")" & vbCrLf
        Next k
        msg = msg & "A ajouter dans OPERATEURS ou dans les alias de l'onglet IMPORT." & vbCrLf
    Else
        msg = msg & vbCrLf & "Tous les operateurs sont reconnus." & vbCrLf
    End If
    If dTypes.Count > 0 Then
        msg = msg & vbCrLf & "TYPES RANGES EN NON PRECISE :" & vbCrLf
        For Each k In dTypes.Keys
            msg = msg & "   - " & k & "   (" & dTypes(k) & ")" & vbCrLf
        Next k
    End If

    PP_EcrireRapport "IMPORT ERREURS DECELEES", msg
    MsgBox PP_Court(msg), vbInformation, "Suivi Pick & Pack"
    Exit Sub

KO:
    Application.Calculation = calcAvant
    Application.ScreenUpdating = True
    MsgBox "Import interrompu." & vbCrLf & vbCrLf & _
           "Erreur " & Err.Number & " : " & Err.Description, vbCritical, "Suivi Pick & Pack"
End Sub


'------------------------------------------------------------------------------
' Chemin du CSV : PARAMETRES!B101, sinon demande a l'utilisateur et memorise.
Private Function PP_CheminRejets() As String
    Dim wsP As Worksheet, chemin As String, choix As Variant

    Set wsP = ThisWorkbook.Worksheets(FEUIL_PARAM)
    chemin = PP_Txt(wsP.Range(CEL_CHEMIN).Value)

    If chemin <> "" Then
        If PP_FichierExiste(chemin) Then
            PP_CheminRejets = chemin
            Exit Function
        End If
        MsgBox "Fichier des rejets introuvable :" & vbCrLf & chemin & vbCrLf & vbCrLf & _
               "Indiquez son nouvel emplacement.", vbExclamation, "Suivi Pick & Pack"
    End If

    choix = Application.GetOpenFilename( _
        "Historique du poste de rejet (*.csv),*.csv,Tous les fichiers (*.*),*.*", 1, _
        "Choisir le fichier historique des rejets (il sera relu a chaque import)")
    If VarType(choix) = vbBoolean Then Exit Function

    wsP.Range(CEL_CHEMIN).Value = CStr(choix)
    PP_CheminRejets = CStr(choix)
End Function


Private Function PP_FichierExiste(ByVal chemin As String) As Boolean
    On Error Resume Next
    PP_FichierExiste = (Len(Dir$(chemin, vbNormal)) > 0)
    On Error GoTo 0
End Function


'------------------------------------------------------------------------------
' Lit tout le fichier en UTF-8 (accents corrects). S'il est verrouille par le
' poste de rejet, lit une copie temporaire. Renvoie "" en cas d'echec.
Private Function PP_LireTexteUtf8(ByVal chemin As String) As String
    Dim tmp As String

    PP_LireTexteUtf8 = PP_LireStream(chemin)
    If Len(PP_LireTexteUtf8) > 0 Then Exit Function

    tmp = Environ$("TEMP") & "\PP_rejets_copie.csv"
    On Error Resume Next
    CreateObject("Scripting.FileSystemObject").CopyFile chemin, tmp, True
    If Err.Number = 0 Then
        On Error GoTo 0
        PP_LireTexteUtf8 = PP_LireStream(tmp)
        On Error Resume Next
        Kill tmp
    End If
    On Error GoTo 0
End Function


Private Function PP_LireStream(ByVal chemin As String) As String
    Dim st As Object

    On Error GoTo fin
    Set st = CreateObject("ADODB.Stream")
    st.Type = 2                    ' adTypeText
    st.Charset = "utf-8"
    st.Open
    st.LoadFromFile chemin
    PP_LireStream = st.ReadText(-1)  ' adReadAll
fin:
    On Error Resume Next
    If Not st Is Nothing Then
        If st.State = 1 Then st.Close
    End If
End Function


'------------------------------------------------------------------------------
' Decoupe une ligne CSV ; gere les champs entre guillemets ("a;b" et "").
Private Function PP_ChampsCsv(ByVal ligne As String, ByVal sep As String) As Variant
    Dim res() As String, n As Long, i As Long, ch As String
    Dim cour As String, entre As Boolean

    If InStr(ligne, """") = 0 Then
        PP_ChampsCsv = Split(ligne, sep)
        Exit Function
    End If

    ReDim res(0 To 0)
    For i = 1 To Len(ligne)
        ch = Mid$(ligne, i, 1)
        If entre Then
            If ch = """" Then
                If Mid$(ligne, i + 1, 1) = """" Then
                    cour = cour & """": i = i + 1
                Else
                    entre = False
                End If
            Else
                cour = cour & ch
            End If
        ElseIf ch = """" Then
            entre = True
        ElseIf ch = sep Then
            ReDim Preserve res(0 To n)
            res(n) = cour: n = n + 1: cour = ""
        Else
            cour = cour & ch
        End If
    Next i
    ReDim Preserve res(0 To n)
    res(n) = cour
    PP_ChampsCsv = res
End Function


Private Function PP_Champ(champs As Variant, ByVal idx As Long) As String
    If idx < 0 Then Exit Function
    If idx > UBound(champs) Then Exit Function
    PP_Champ = Trim$(Replace(CStr(champs(idx)), ChrW(160), " "))
End Function


' Repere les colonnes par libelle. Faux si une colonne obligatoire manque.
Private Function PP_ReperColonnes(entete As Variant) As Boolean
    Dim i As Long, lab As String

    ixDate = -1: ixHeure = -1: ixCont = -1: ixType = -1: ixRef = -1
    ixEmpl = -1: ixOp = -1: ixMat = -1: ixCom = -1: ixId = -1

    For i = LBound(entete) To UBound(entete)
        lab = PP_Norm(CStr(entete(i)))
        Select Case lab
            Case "DATE":                         If ixDate < 0 Then ixDate = i
            Case "HEURE":                        If ixHeure < 0 Then ixHeure = i
            Case "CONTENANT":                    If ixCont < 0 Then ixCont = i
            Case "TYPE", "TYPE ERREUR":          If ixType < 0 Then ixType = i
            Case "REF", "REFERENCE":             If ixRef < 0 Then ixRef = i
            Case "EMPLACEMENT", "ADRESSE":       If ixEmpl < 0 Then ixEmpl = i
            Case "OPERATEUR", "NOM PRENOM":      If ixOp < 0 Then ixOp = i
            Case "MATRICULE", "CODE OP":         If ixMat < 0 Then ixMat = i
            Case "COMMENTAIRE":                  If ixCom < 0 Then ixCom = i
            Case "ID":                           If ixId < 0 Then ixId = i
        End Select
    Next i

    PP_ReperColonnes = (ixDate >= 0 And ixType >= 0 And (ixOp >= 0 Or ixMat >= 0))
End Function


' Date du CSV : aaaa-mm-jj (format du poste de rejet) ou jj/mm/aaaa.
' Renvoie le numero de serie du jour, 0 si illisible.
Private Function PP_DateCsv(ByVal s As String) As Long
    Dim j As Long, m As Long, a As Long

    s = Trim$(s)
    If Len(s) < 10 Then Exit Function
    If Mid$(s, 5, 1) = "-" Or Mid$(s, 5, 1) = "/" Then
        a = Val(Left$(s, 4)): m = Val(Mid$(s, 6, 2)): j = Val(Mid$(s, 9, 2))
    ElseIf Mid$(s, 3, 1) = "/" Or Mid$(s, 3, 1) = "-" Or Mid$(s, 3, 1) = "." Then
        j = Val(Left$(s, 2)): m = Val(Mid$(s, 4, 2)): a = Val(Mid$(s, 7, 4))
    Else
        Exit Function
    End If
    If PP_DateValide(j, m, a) Then PP_DateCsv = CLng(DateSerial(a, m, j))
End Function


'------------------------------------------------------------------------------
' Premier jour que le CSV a le droit de remplacer.
'   PARAMETRES!B103 rempli : cette date.
'   Sinon : le lendemain de la derniere journee venue d'un fichier mensuel
'   (lignes dont la SOURCE ne commence pas par REJETS).
Private Function PP_LimiteMensuels(wsE As Worksheet) As Long
    Dim der As Long, src As Variant, r As Long, d As Long, maxi As Long

    PP_LimiteMensuels = PP_Serie(ThisWorkbook.Worksheets(FEUIL_PARAM).Range(CEL_BASCULE).Value)
    If PP_LimiteMensuels > 0 Then Exit Function

    der = PP_DerLigne(wsE, "1,3", LIG_DEB)
    If der < LIG_DEB Then Exit Function
    src = PP_Bloc(wsE, LIG_DEB, der, 1, 10)
    For r = 1 To UBound(src, 1)
        d = PP_Serie(src(r, 1))
        If d > maxi Then
            If UCase$(Left$(PP_Txt(src(r, 10)), Len(PREFIXE_SOURCE))) <> PREFIXE_SOURCE Then maxi = d
        End If
    Next r
    If maxi > 0 Then PP_LimiteMensuels = maxi + 1
End Function


' Operateur du registre : par matricule, sinon par nom (alias compris).
' Un "nom" fait uniquement de chiffres est traite comme un matricule.
Private Function PP_OperateurRejet(ByVal matBrut As String, ByVal nomBrut As String, _
                                   dMat As Object, dNoms As Object, dAlias As Object) As String
    Dim m As String

    m = PP_NormMat(matBrut)
    If m <> "" Then
        If dMat.Exists(m) Then PP_OperateurRejet = dMat(m): Exit Function
    End If

    If nomBrut <> "" Then
        If PP_Norm(nomBrut) Like "*[A-Z]*" Then
            PP_OperateurRejet = PP_ResoudreNom(nomBrut, dNoms, dAlias)
        Else
            m = PP_NormMat(nomBrut)
            If m <> "" Then
                If dMat.Exists(m) Then PP_OperateurRejet = dMat(m)
            End If
        End If
    End If
End Function


' Type du poste de rejet -> type du journal ERREURS, plus le detail et la
' reference preparee (pour une erreur de reference).
Private Sub PP_TypeRejet(ByVal brut As String, ByVal commentaire As String, dTypes As Object, _
                         ByRef typ As String, ByRef det As String, ByRef refPrep As String)
    Dim k As String

    k = PP_Norm(brut)
    det = commentaire
    refPrep = ""

    If k = "REFERENCE" Or k = "REF" Or k = "ERREUR REF" Then
        typ = "ERREUR REF"
        If PP_Norm(Left$(commentaire, 11)) = "REF TROUVEE" Then
            refPrep = Trim$(Mid$(commentaire, 12))
        Else
            refPrep = commentaire
        End If
    ElseIf Left$(k, 8) = "QUANTITE" Or Left$(k, 3) = "QTE" Then
        If InStr(brut, "+") > 0 Then
            typ = "QTE +"
        Else
            typ = "QTE -"
        End If
    ElseIf k = "ORIENTATION" Then
        typ = "ORIENTATION"
    ElseIf Left$(k, 8) = "MANQUANT" Then
        typ = "QTE -"
        det = Trim$("MANQUANTE " & commentaire)
    Else
        typ = "NON PRECISE"
        If k <> "" Then det = Trim$(brut & " " & commentaire)
        If k <> "" And k <> "AUTRE" And k <> "NON PRECISE" Then
            If dTypes.Exists(brut) Then dTypes(brut) = dTypes(brut) + 1 Else dTypes.Add brut, 1
        End If
    End If
End Sub


Private Function PP_CommentaireRejet(ByVal contenant As String, ByVal heure As String) As String
    If contenant <> "" Then PP_CommentaireRejet = "Contenant " & contenant
    If heure <> "" Then
        If PP_CommentaireRejet <> "" Then PP_CommentaireRejet = PP_CommentaireRejet & " - "
        PP_CommentaireRejet = PP_CommentaireRejet & Left$(heure, 5)
    End If
End Function


'------------------------------------------------------------------------------
' Supprime du journal toutes les lignes dont la date fait partie des journees
' reimportees : garantit qu'un import relance ne double jamais les erreurs.
Private Sub PP_PurgerJournees(wsE As Worksheet, dJours As Object)
    Dim der As Long, r As Long, a As Variant
    Dim garde() As Variant, n As Long, c As Long, src As Variant

    der = PP_DerLigne(wsE, "1,2,3,4,5,6,7,8,9,10,11", LIG_DEB)
    If der < LIG_DEB Then Exit Sub

    src = PP_Bloc(wsE, LIG_DEB, der, 1, 10)
    ReDim garde(1 To der - LIG_DEB + 1, 1 To 10)
    n = 0
    For r = 1 To UBound(src, 1)
        a = src(r, 1)
        If PP_Serie(a) > 0 Then
            If Not dJours.Exists(PP_Serie(a)) Then
                n = n + 1
                For c = 1 To 10
                    garde(n, c) = src(r, c)
                Next c
            End If
        End If
    Next r

    wsE.Range("A" & LIG_DEB & ":K" & der).ClearContents
    If n > 0 Then wsE.Range("A" & LIG_DEB).Resize(n, 10).Value = garde
End Sub


'------------------------------------------------------------------------------
Private Sub PP_EcrireErreurs(wsE As Worksheet, lignes As Collection)
    Dim der As Long, n As Long, i As Long
    Dim t() As Variant, it As Variant

    n = lignes.Count
    If n = 0 Then GoTo fin

    der = PP_DerLigne(wsE, "1,3", LIG_DEB)
    If der < LIG_ENTETE Then der = LIG_ENTETE

    ReDim t(1 To n, 1 To 10)
    i = 0
    For Each it In lignes
        i = i + 1
        t(i, 1) = CDate(it(0))        ' DATE
        t(i, 2) = ""                  ' MATRICULE (formule ci-dessous)
        t(i, 3) = it(1)               ' NOM PRENOM
        t(i, 4) = it(2)               ' TYPE ERREUR
        t(i, 5) = it(3)               ' DETAIL
        t(i, 6) = it(4)               ' ADRESSE
        t(i, 7) = it(5)               ' REF COMMANDEE
        t(i, 8) = it(6)               ' REF PREPAREE
        t(i, 9) = it(7)               ' COMMENTAIRE
        t(i, 10) = it(8)              ' SOURCE
    Next it

    ' colonnes texte : une reference comme 000248759098 garde ses zeros
    wsE.Range("E" & der + 1).Resize(n, 6).NumberFormat = "@"
    wsE.Range("A" & der + 1).Resize(n, 10).Value = t

fin:
    der = PP_DerLigne(wsE, "1,3", LIG_DEB)
    If der < LIG_DEB Then Exit Sub

    wsE.Range("A" & LIG_DEB & ":A" & der).NumberFormat = "dd/mm/yyyy"
    wsE.Range("B" & LIG_DEB & ":B" & der).Formula = _
        "=IF($C5="""","""",IFERROR(INDEX(OPERATEURS!$A$7:$A$70,MATCH($C5,OPERATEURS!$D$7:$D$70,0)),""""))"
    wsE.Range("K" & LIG_DEB & ":K" & der).Formula = "=IF($C5="""","""",$A5&""|""&$C5)"

    On Error Resume Next
    With wsE.Sort
        .SortFields.Clear
        .SortFields.Add Key:=wsE.Range("A" & LIG_DEB & ":A" & der), Order:=xlAscending
        .SortFields.Add Key:=wsE.Range("C" & LIG_DEB & ":C" & der), Order:=xlAscending
        .SetRange wsE.Range("A" & LIG_DEB & ":K" & der)
        .Header = xlNo
        .Apply
    End With
    On Error GoTo 0
End Sub
